class_name PowerGenerator
extends Node3D

signal state_changed()

@export var max_watts: float = GameBalance.MAIN_GEN_WATTS
@export var overload_trip_seconds: float = GameBalance.OVERLOAD_GRACE_SEC

var current_watts: float = 0.0
var breaker_closed: bool = true
var breaker_tripped: bool = false
var _overload_timer: float = 0.0
var _hum_audio: AudioStreamPlayer3D = null
var _transient_audio: AudioStreamPlayer3D = null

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
	_ensure_audio_players()
	_sync_audio_state()
	_update_gauge()


func _ensure_audio_players() -> void:
	if _hum_audio == null:
		_hum_audio = AudioStreamPlayer3D.new()
		_hum_audio.name = "HumAudio"
		_hum_audio.stream = DiegeticAudioSynth.get_mains_50hz_hum_loop()
		_hum_audio.max_distance = 18.0
		_hum_audio.unit_size = 2.6
		_hum_audio.volume_db = -10.0
		add_child(_hum_audio)
	if _transient_audio == null:
		_transient_audio = AudioStreamPlayer3D.new()
		_transient_audio.name = "TransientAudio"
		_transient_audio.max_distance = 26.0
		_transient_audio.unit_size = 4.0
		_transient_audio.volume_db = -4.0
		add_child(_transient_audio)


func _sync_audio_state() -> void:
	if not is_inside_tree():
		return
	_ensure_audio_players()
	if breaker_closed:
		if not _hum_audio.playing:
			_hum_audio.play()
		var load_ratio: float = clampf(current_watts / maxf(max_watts, 1.0), 0.0, 1.2)
		_hum_audio.pitch_scale = lerpf(0.98, 1.16, load_ratio)
		_hum_audio.volume_db = lerpf(-11.0, -4.5, clampf(load_ratio, 0.0, 1.0))
	else:
		# Sharp instantaneous cut on blackout
		if _hum_audio.playing:
			_hum_audio.stop()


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

	_sync_audio_state()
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
	var was_closed: bool = breaker_closed
	breaker_closed = active
	if active:
		breaker_tripped = false
		_overload_timer = 0.0
	else:
		current_watts = 0.0
		if was_closed and is_inside_tree():
			_ensure_audio_players()
			if _hum_audio.playing:
				_hum_audio.stop()
			_transient_audio.stream = DiegeticAudioSynth.get_breaker_trip_blackout_sound()
			_transient_audio.play()
	_sync_audio_state()
	_update_gauge()
	state_changed.emit()
