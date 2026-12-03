class_name NoiseBus
extends Node3D

signal noise_emitted(origin: Vector3, radius: float, loudness: float, tag: StringName, instigator: Node)

const WALL_MUFFLE_RADIUS_MULT: float = 0.55
const WALL_MUFFLE_LOUDNESS_MULT: float = 0.50
const EVENT_LIFETIME_SEC: float = 2.2

var _active_events: Array[Dictionary] = []


func _ready() -> void:
	add_to_group("noise_bus")


func _process(delta: float) -> void:
	if _active_events.is_empty():
		return
	var kept: Array[Dictionary] = []
	for evt: Dictionary in _active_events:
		var ttl: float = float(evt["ttl"]) - delta
		if ttl > 0.0:
			evt["ttl"] = ttl
			kept.append(evt)
	_active_events = kept


func clear_events() -> void:
	_active_events.clear()


func emit_noise(origin: Vector3, radius: float, loudness: float, tag: StringName, instigator: Node = null) -> void:
	if radius <= 0.05 or loudness <= 0.01:
		return
	_active_events.append({
		"origin": origin,
		"radius": radius,
		"loudness": clampf(loudness, 0.0, 1.5),
		"tag": tag,
		"instigator": instigator,
		"ttl": EVENT_LIFETIME_SEC,
		"max_ttl": EVENT_LIFETIME_SEC,
	})
	noise_emitted.emit(origin, radius, loudness, tag, instigator)


func get_audible_loudness_at(
	listener_pos: Vector3,
	origin: Vector3,
	radius: float,
	loudness: float,
	hearing_multiplier: float = 1.0
) -> float:
	var eff_radius: float = radius * maxf(hearing_multiplier, 0.1)
	var eff_loudness: float = loudness
	var dist: float = listener_pos.distance_to(origin)
	if dist > eff_radius:
		return 0.0

	if is_inside_tree() and dist > 0.35:
		var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var query := PhysicsRayQueryParameters3D.create(origin + Vector3.UP * 0.25, listener_pos + Vector3.UP * 0.25, 1)
		query.hit_from_inside = false
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			eff_radius *= WALL_MUFFLE_RADIUS_MULT
			eff_loudness *= WALL_MUFFLE_LOUDNESS_MULT
			if dist > eff_radius:
				return 0.0

	var falloff: float = 1.0 - clampf(dist / maxf(eff_radius, 0.01), 0.0, 1.0)
	return eff_loudness * falloff


func query_strongest_audible_noise(listener_pos: Vector3, hearing_multiplier: float = 1.0) -> Dictionary:
	var best_score: float = 0.0
	var best_event: Dictionary = {}
	for evt: Dictionary in _active_events:
		var age_weight: float = clampf(float(evt["ttl"]) / float(evt["max_ttl"]), 0.15, 1.0)
		var score: float = get_audible_loudness_at(
			listener_pos,
			evt["origin"] as Vector3,
			float(evt["radius"]),
			float(evt["loudness"]),
			hearing_multiplier
		) * age_weight
		if score > best_score:
			best_score = score
			best_event = evt.duplicate()
			best_event["audible_strength"] = score
	return best_event


static func emit_from(context: Node, origin: Vector3, radius: float, loudness: float, tag: StringName, instigator: Node = null) -> void:
	if not is_instance_valid(context) or not context.is_inside_tree():
		return
	var tree: SceneTree = context.get_tree()
	if tree == null:
		return
	var bus: Node = tree.get_first_node_in_group("noise_bus")
	if bus is NoiseBus:
		(bus as NoiseBus).emit_noise(origin, radius, loudness, tag, instigator)
