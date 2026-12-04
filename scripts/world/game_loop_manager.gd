class_name GameLoopManager
extends Node3D

enum Phase {
	INFILTRATION,
	TURBINE_STABILIZING,
	EXTRACTION_COUNTDOWN,
	ROUND_TRANSITION,
}

signal phase_changed(new_phase: Phase)
signal extraction_started(duration_sec: float)
signal extraction_completed(victory: bool, total_extractions: int)

@export var turbine_stabilize_sec: float = 2.5
@export var extraction_duration_sec: float = 90.0
@export var pad_extract_hold_sec: float = 3.0
@export var frenzy_reinforcements_count: int = 2

var current_phase: Phase = Phase.INFILTRATION
var completed_extractions: int = 0
var time_remaining_sec: float = 0.0

var _main_scene: Node = null
var _entity_director: EntityDirector = null
var _light_system: LightSystem = null
var _noise_bus: NoiseBus = null
var _players_root: Node = null

var _main_turbine: PowerConsumer = null
var _extraction_zone: ExtractionZone = null
var _emergency_strobes: Array[Node] = []
var _countdown_panels: Array[DiegeticCountdownPanel] = []
var _quota_panels: Array[DiegeticCountdownPanel] = []
var _turbine_rotors: Array[Node3D] = []

var _stabilize_elapsed: float = 0.0
var _pad_hold_elapsed: float = 0.0
var _clock: float = 0.0
var _klaxon_timer: float = 0.0
var _wipe_delay_timer: float = -1.0
var _round_token: int = 0

var _turbine_hum_audio: AudioStreamPlayer3D = null
var _klaxon_audio: AudioStreamPlayer3D = null
var _outcome_audio: AudioStreamPlayer3D = null


func _ready() -> void:
	add_to_group("game_loop_manager")
	_ensure_audio_players()


func configure(
	main_scene: Node,
	entity_director: EntityDirector,
	light_system: LightSystem,
	noise_bus: NoiseBus,
	players_root: Node
) -> void:
	_main_scene = main_scene
	_entity_director = entity_director
	_light_system = light_system
	_noise_bus = noise_bus
	_players_root = players_root


func _ensure_audio_players() -> void:
	if _turbine_hum_audio == null:
		_turbine_hum_audio = AudioStreamPlayer3D.new()
		_turbine_hum_audio.stream = DiegeticAudioSynth.get_turbine_hum_loop()
		_turbine_hum_audio.max_distance = 22.0
		_turbine_hum_audio.unit_size = 3.2
		_turbine_hum_audio.volume_db = -8.0
		add_child(_turbine_hum_audio)

	if _klaxon_audio == null:
		_klaxon_audio = AudioStreamPlayer3D.new()
		_klaxon_audio.stream = DiegeticAudioSynth.get_extraction_klaxon_pulse()
		_klaxon_audio.max_distance = 28.0
		_klaxon_audio.unit_size = 4.0
		_klaxon_audio.volume_db = -7.0
		add_child(_klaxon_audio)

	if _outcome_audio == null:
		_outcome_audio = AudioStreamPlayer3D.new()
		_outcome_audio.max_distance = 30.0
		_outcome_audio.unit_size = 5.0
		_outcome_audio.volume_db = -4.0
		add_child(_outcome_audio)


func begin_round(round_num: int) -> void:
	_round_token += 1
	_stabilize_elapsed = 0.0
	_pad_hold_elapsed = 0.0
	extraction_duration_sec = GameBalance.get_extraction_duration(round_num)
	var player_cnt: int = _players_root.get_child_count() if is_instance_valid(_players_root) else 1
	frenzy_reinforcements_count = GameBalance.get_frenzy_reinforcements(player_cnt)
	time_remaining_sec = extraction_duration_sec
	_klaxon_timer = 0.5
	_wipe_delay_timer = -1.0

	_ensure_audio_players()
	if _turbine_hum_audio.playing:
		_turbine_hum_audio.stop()

	_discover_round_nodes()
	if is_instance_valid(_entity_director):
		_entity_director.set_frenzy_mode(false)

	_set_strobes_active(false, 0.0)
	for panel: DiegeticCountdownPanel in _countdown_panels:
		if is_instance_valid(panel):
			panel.set_standby()
	for q_panel: DiegeticCountdownPanel in _quota_panels:
		if is_instance_valid(q_panel):
			q_panel.set_quota_count(completed_extractions)
	if is_instance_valid(_extraction_zone):
		_extraction_zone.set_pad_visual_state(false, 0.0, 0.0)

	_set_phase(Phase.INFILTRATION)
	print("Phase 5 GameLoopManager | Round %d started (INFILTRATION, Completed Shifts: %d)" % [round_num, completed_extractions])


func _discover_round_nodes() -> void:
	_main_turbine = null
	_extraction_zone = null
	_emergency_strobes.clear()
	_countdown_panels.clear()
	_quota_panels.clear()
	_turbine_rotors.clear()

	if not is_inside_tree() or get_tree() == null:
		return
	var tree: SceneTree = get_tree()

	var t_node: Node = tree.get_first_node_in_group("main_turbine")
	if t_node is PowerConsumer:
		_main_turbine = t_node as PowerConsumer

	var ez_node: Node = tree.get_first_node_in_group("extraction_zone")
	if ez_node is ExtractionZone:
		_extraction_zone = ez_node as ExtractionZone

	_emergency_strobes = tree.get_nodes_in_group("emergency_strobes")
	for node: Node in tree.get_nodes_in_group("countdown_displays"):
		if node is DiegeticCountdownPanel:
			_countdown_panels.append(node as DiegeticCountdownPanel)
	for node: Node in tree.get_nodes_in_group("quota_displays"):
		if node is DiegeticCountdownPanel:
			_quota_panels.append(node as DiegeticCountdownPanel)
	for node: Node in tree.get_nodes_in_group("turbine_rotors"):
		if node is Node3D:
			_turbine_rotors.append(node as Node3D)


func _process(delta: float) -> void:
	_clock += delta

	if _is_network_client():
		_process_client_visuals(delta)
		return

	if current_phase == Phase.ROUND_TRANSITION:
		if _wipe_delay_timer > 0.0:
			_wipe_delay_timer -= delta
			if _wipe_delay_timer <= 0.0:
				_wipe_delay_timer = -1.0
				if is_instance_valid(_main_scene) and _main_scene.has_method("start_next_round"):
					_main_scene.call("start_next_round")
		return

	if _check_total_crew_wipe():
		_trigger_round_failure("Crew wiped out — resetting shift at SpawnBay.")
		return

	match current_phase:
		Phase.INFILTRATION:
			if is_instance_valid(_main_turbine) and _main_turbine.is_powered:
				_stabilize_elapsed = 0.0
				_set_phase(Phase.TURBINE_STABILIZING)
		Phase.TURBINE_STABILIZING:
			if not is_instance_valid(_main_turbine) or not _main_turbine.is_powered:
				_stabilize_elapsed = 0.0
				_set_phase(Phase.INFILTRATION)
				return
			_spin_turbine_rotors(delta, 2.5)
			_stabilize_elapsed += delta
			if _stabilize_elapsed >= turbine_stabilize_sec:
				_lock_turbine_and_start_extraction()
		Phase.EXTRACTION_COUNTDOWN:
			_process_extraction_countdown(delta)


func _lock_turbine_and_start_extraction() -> void:
	if is_instance_valid(_main_turbine):
		_main_turbine.locked_online = true
		_main_turbine.set_powered_state(true, false)
		_turbine_hum_audio.global_position = _main_turbine.global_position
		if not _turbine_hum_audio.playing:
			_turbine_hum_audio.play()

	time_remaining_sec = extraction_duration_sec
	_pad_hold_elapsed = 0.0
	_klaxon_timer = 0.25
	_set_phase(Phase.EXTRACTION_COUNTDOWN)
	extraction_started.emit(extraction_duration_sec)

	if is_instance_valid(_entity_director):
		_entity_director.set_frenzy_mode(true)
		var avoid_pos: Vector3 = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
		var reinforce_seed: int = 4242 + (int(_main_scene.get("current_seed")) if is_instance_valid(_main_scene) else 0)
		_entity_director.spawn_frenzy_reinforcements(frenzy_reinforcements_count, avoid_pos, reinforce_seed)

	var turbine_pos: Vector3 = _main_turbine.global_position if is_instance_valid(_main_turbine) else Vector3.ZERO
	NoiseBus.emit_from(self, turbine_pos, 26.0, 1.0, &"turbine_online", self)
	print("Phase 5 | MAIN TURBINE ONLINE! Extraction countdown %.0fs — FRENZY ACTIVE!" % extraction_duration_sec)


func _process_extraction_countdown(delta: float) -> void:
	_spin_turbine_rotors(delta, 8.5)
	time_remaining_sec = maxf(0.0, time_remaining_sec - delta)
	var ratio: float = clampf(time_remaining_sec / maxf(extraction_duration_sec, 1.0), 0.0, 1.0)

	for panel: DiegeticCountdownPanel in _countdown_panels:
		if is_instance_valid(panel):
			panel.set_countdown_ratio(ratio, _clock)

	var blink_rate: float = 16.0 if ratio < 0.25 else 7.0
	var strobe_on: bool = sin(_clock * blink_rate) > 0.15
	_set_strobes_active(strobe_on, 2.8 if ratio < 0.25 else 2.2)

	_klaxon_timer -= delta
	if _klaxon_timer <= 0.0:
		_klaxon_timer = 0.85 if ratio < 0.20 else (1.8 if ratio < 0.50 else 3.6)
		var horn_pos: Vector3 = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
		_klaxon_audio.global_position = horn_pos + Vector3(0.0, 2.6, 0.0)
		_klaxon_audio.play()
		NoiseBus.emit_from(self, horn_pos, 18.0, 0.65, &"extraction_alarm", self)

	# Auto-extraction when all living players hold inside SpawnBay ExtractionZone
	var living_players: Array[PlayerController] = _get_living_players()
	var hold_ready: bool = false
	if is_instance_valid(_extraction_zone) and not living_players.is_empty():
		var inside_players: Array[PlayerController] = _extraction_zone.get_players_inside()
		hold_ready = inside_players.size() >= living_players.size()
		if hold_ready:
			_pad_hold_elapsed += delta
		else:
			_pad_hold_elapsed = maxf(0.0, _pad_hold_elapsed - delta * 1.5)
		_extraction_zone.set_pad_visual_state(true, clampf(_pad_hold_elapsed / maxf(pad_extract_hold_sec, 0.1), 0.0, 1.0), _clock)
		if _pad_hold_elapsed >= pad_extract_hold_sec:
			_complete_extraction_victory()
			return

	if time_remaining_sec <= 0.0:
		_trigger_timeout_blackout()


func on_departure_console_activated() -> void:
	if current_phase == Phase.ROUND_TRANSITION:
		return
	if current_phase == Phase.EXTRACTION_COUNTDOWN:
		var living: Array[PlayerController] = _get_living_players()
		var any_in_bay: bool = false
		if is_instance_valid(_extraction_zone):
			for pc: PlayerController in living:
				if pc.global_position.distance_to(_extraction_zone.global_position) <= 9.5:
					any_in_bay = true
					break
		if any_in_bay or living.is_empty():
			_complete_extraction_victory()
		return

	# During INFILTRATION / TURBINE_STABILIZING, the rear console acts as a manual shift reroll
	if is_instance_valid(_main_scene) and _main_scene.has_method("start_next_round"):
		_main_scene.call("start_next_round")


func _complete_extraction_victory() -> void:
	if current_phase == Phase.ROUND_TRANSITION:
		return
	completed_extractions += 1
	_set_phase(Phase.ROUND_TRANSITION)
	if is_instance_valid(_entity_director):
		_entity_director.set_frenzy_mode(false)
	_set_strobes_active(false, 0.0)
	if _turbine_hum_audio.playing:
		_turbine_hum_audio.stop()

	for q_panel: DiegeticCountdownPanel in _quota_panels:
		if is_instance_valid(q_panel):
			q_panel.set_quota_count(completed_extractions)

	_outcome_audio.global_position = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
	_outcome_audio.stream = DiegeticAudioSynth.get_extraction_outcome_sound(true)
	_outcome_audio.play()

	print("Phase 5 | EXTRACTION SUCCESS! Completed Shifts: %d — advancing to next procedural round..." % completed_extractions)
	extraction_completed.emit(true, completed_extractions)
	_wipe_delay_timer = 1.6


func _trigger_timeout_blackout() -> void:
	if get_tree() != null:
		for g_node: Node in get_tree().get_nodes_in_group("power_generators"):
			if g_node is PowerGenerator:
				var gen := g_node as PowerGenerator
				if is_instance_valid(gen.breaker_lever):
					gen.breaker_lever.set_lever_state(false, true)
	for pc: PlayerController in _get_living_players():
		pc.eliminate_immediately()
	_trigger_round_failure("Extraction timer expired! Blackout lockdown triggered.")


func _trigger_round_failure(reason: String) -> void:
	if current_phase == Phase.ROUND_TRANSITION:
		return
	completed_extractions = 0
	_set_phase(Phase.ROUND_TRANSITION)
	if is_instance_valid(_entity_director):
		_entity_director.set_frenzy_mode(false)
	_set_strobes_active(false, 0.0)
	if _turbine_hum_audio.playing:
		_turbine_hum_audio.stop()

	_outcome_audio.global_position = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
	_outcome_audio.stream = DiegeticAudioSynth.get_extraction_outcome_sound(false)
	_outcome_audio.play()

	print("Phase 5 | ROUND FAILED: %s Resetting shift streak." % reason)
	extraction_completed.emit(false, 0)
	_wipe_delay_timer = 3.2


func _get_living_players() -> Array[PlayerController]:
	var list: Array[PlayerController] = []
	if not is_instance_valid(_players_root):
		return list
	for child: Node in _players_root.get_children():
		if child is PlayerController:
			var pc := child as PlayerController
			if pc.current_state != PlayerController.State.ELIMINATED:
				list.append(pc)
	return list


func _check_total_crew_wipe() -> bool:
	if not is_instance_valid(_players_root):
		return false
	var total_players: int = 0
	var eliminated_players: int = 0
	for child: Node in _players_root.get_children():
		if child is PlayerController:
			total_players += 1
			if (child as PlayerController).current_state == PlayerController.State.ELIMINATED:
				eliminated_players += 1
	return total_players > 0 and eliminated_players >= total_players


func _spin_turbine_rotors(delta: float, speed_rad: float) -> void:
	for rotor: Node3D in _turbine_rotors:
		if is_instance_valid(rotor):
			rotor.rotate_y(delta * speed_rad)


func _set_strobes_active(active: bool, energy: float) -> void:
	for strobe: Node in _emergency_strobes:
		if not is_instance_valid(strobe):
			continue
		var light_node: Node = strobe.get_node_or_null("StrobeLight")
		if light_node is Light3D:
			var l := light_node as Light3D
			l.visible = active
			if active and energy > 0.0:
				l.light_energy = energy
		var fix_node: Node = strobe.get_node_or_null("StrobeFixture")
		if fix_node != null and fix_node.has_method("set_lit"):
			fix_node.call("set_lit", active)


func _is_network_client() -> bool:
	if not is_inside_tree() or get_tree() == null:
		return false
	var nm: Node = get_tree().get_first_node_in_group("network_manager")
	if nm != null and nm.has_method("is_client_peer"):
		return bool(nm.call("is_client_peer"))
	return false


func apply_network_sync(phase_int: int, time_rem: float, ext_count: int, pad_hold: float) -> void:
	var prev_phase: Phase = current_phase
	var next_phase := clampi(phase_int, 0, Phase.ROUND_TRANSITION) as Phase
	time_remaining_sec = time_rem
	_pad_hold_elapsed = pad_hold

	if completed_extractions != ext_count:
		completed_extractions = ext_count
		for q_panel: DiegeticCountdownPanel in _quota_panels:
			if is_instance_valid(q_panel):
				q_panel.set_quota_count(completed_extractions)

	if prev_phase != next_phase:
		_set_phase(next_phase)
		if next_phase == Phase.EXTRACTION_COUNTDOWN:
			if is_instance_valid(_main_turbine):
				_main_turbine.locked_online = true
				_main_turbine.set_powered_state(true, false)
				_turbine_hum_audio.global_position = _main_turbine.global_position
				if not _turbine_hum_audio.playing:
					_turbine_hum_audio.play()
			if is_instance_valid(_entity_director):
				_entity_director.set_frenzy_mode(true)
				var avoid_pos: Vector3 = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
				var reinforce_seed: int = 4242 + (int(_main_scene.get("current_seed")) if is_instance_valid(_main_scene) else 0)
				_entity_director.spawn_frenzy_reinforcements(frenzy_reinforcements_count, avoid_pos, reinforce_seed)
			extraction_started.emit(extraction_duration_sec)
		elif next_phase == Phase.ROUND_TRANSITION:
			if _turbine_hum_audio.playing:
				_turbine_hum_audio.stop()
			_set_strobes_active(false, 0.0)
			if is_instance_valid(_entity_director):
				_entity_director.set_frenzy_mode(false)
			var vic: bool = completed_extractions > 0
			_outcome_audio.global_position = _extraction_zone.global_position if is_instance_valid(_extraction_zone) else Vector3.ZERO
			_outcome_audio.stream = DiegeticAudioSynth.get_extraction_outcome_sound(vic)
			_outcome_audio.play()
			extraction_completed.emit(vic, completed_extractions)


func _process_client_visuals(delta: float) -> void:
	match current_phase:
		Phase.TURBINE_STABILIZING:
			_spin_turbine_rotors(delta, 2.5)
		Phase.EXTRACTION_COUNTDOWN:
			_spin_turbine_rotors(delta, 8.5)
			var ratio: float = clampf(time_remaining_sec / maxf(extraction_duration_sec, 1.0), 0.0, 1.0)
			for panel: DiegeticCountdownPanel in _countdown_panels:
				if is_instance_valid(panel):
					panel.set_countdown_ratio(ratio, _clock)
			var blink_rate: float = 16.0 if ratio < 0.25 else 7.0
			var strobe_on: bool = sin(_clock * blink_rate) > 0.15
			_set_strobes_active(strobe_on, 2.8 if ratio < 0.25 else 2.2)
			if is_instance_valid(_extraction_zone):
				_extraction_zone.set_pad_visual_state(true, clampf(_pad_hold_elapsed / maxf(pad_extract_hold_sec, 0.1), 0.0, 1.0), _clock)


func _set_phase(next_phase: Phase) -> void:
	if current_phase == next_phase:
		return
	current_phase = next_phase
	phase_changed.emit(current_phase)
