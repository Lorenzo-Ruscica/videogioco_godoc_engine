class_name WattGauge3D
extends Node3D

var _target_angle_deg: float = 110.0
var _current_angle_deg: float = 110.0
var _vibration_amount: float = 0.0
var _overloaded: bool = false

@onready var needle_pivot: Node3D = $NeedlePivot
@onready var led_green: LightFixture = $LedGreen
@onready var led_amber: LightFixture = $LedAmber
@onready var led_red: LightFixture = $LedRed


func _process(delta: float) -> void:
	_current_angle_deg = lerpf(_current_angle_deg, _target_angle_deg, clampf(10.0 * delta, 0.0, 1.0))
	var jitter: float = 0.0
	if _vibration_amount > 0.001:
		jitter = sin(float(Time.get_ticks_msec()) * 0.06) * 7.5 * _vibration_amount
	if is_instance_valid(needle_pivot):
		needle_pivot.rotation_degrees.z = _current_angle_deg + jitter

	if _overloaded and is_instance_valid(led_red):
		var blink: bool = int(float(Time.get_ticks_msec()) / 160.0) % 2 == 0
		led_red.set_lit(blink)


func set_reading(current_watts: float, max_watts: float, breaker_tripped: bool) -> void:
	if breaker_tripped:
		_target_angle_deg = 110.0
		_vibration_amount = 0.0
		_overloaded = false
		if is_instance_valid(led_green):
			led_green.set_lit(false)
		if is_instance_valid(led_amber):
			led_amber.set_lit(false)
		if is_instance_valid(led_red):
			led_red.set_lit(true)
		return

	var ratio: float = clampf(current_watts / maxf(max_watts, 1.0), 0.0, 1.15)
	_target_angle_deg = lerpf(110.0, -110.0, clampf(ratio, 0.0, 1.05))
	_vibration_amount = clampf((ratio - 0.80) * 3.5, 0.0, 1.5) if ratio >= 0.80 else 0.0
	_overloaded = ratio > 1.0

	if is_instance_valid(led_green):
		led_green.set_lit(ratio < 0.85)
	if is_instance_valid(led_amber):
		led_amber.set_lit(ratio >= 0.60 and ratio < 0.92)
	if is_instance_valid(led_red) and not _overloaded:
		led_red.set_lit(ratio >= 0.80)
