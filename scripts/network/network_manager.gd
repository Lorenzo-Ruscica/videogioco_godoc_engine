class_name NetworkManager
extends Node

enum Mode {
	SOLO,
	HOST,
	CLIENT,
}

const DEFAULT_PORT: int = 7777
const MAX_CLIENTS: int = 3
const DEFAULT_JOIN_IP: String = "127.0.0.1"
const USER_CFG_PATH: String = "user://network.cfg"
const PLAYER_SCENE: PackedScene = preload("res://scenes/player/player.tscn")

signal mode_changed(new_mode: Mode)
signal crew_roster_changed(slots_occupied: Array[bool])

var mode: Mode = Mode.SOLO
var listen_port: int = DEFAULT_PORT
var target_ip: String = DEFAULT_JOIN_IP
var peer_slots: Dictionary = {1: 0} # peer_id -> slot 0..3

var _main_scene: Node = null
var _players_root: Node = null
var _entities_root: Node = null
var _facility_generator: ProceduralFacilityGenerator = null
var _game_loop_manager: GameLoopManager = null
var _voice_chat_manager: VoiceChatManager = null

var _auto_cli_mode: Mode = Mode.SOLO
var _interactables_by_key: Dictionary = {}
var _items_by_id: Dictionary = {}
var _player_sync_timer: float = 0.0
var _world_sync_timer: float = 0.0
var _host_forced_state_guard: bool = false


func _ready() -> void:
	add_to_group("network_manager")
	_load_network_config()
	_parse_cli_args()


func configure(
	main_scene: Node,
	players_root: Node,
	entities_root: Node,
	facility_generator: ProceduralFacilityGenerator,
	game_loop_manager: GameLoopManager,
	voice_chat_manager: VoiceChatManager
) -> void:
	_main_scene = main_scene
	_players_root = players_root
	_entities_root = entities_root
	_facility_generator = facility_generator
	_game_loop_manager = game_loop_manager
	_voice_chat_manager = voice_chat_manager

	_ensure_local_player_registered(1, 0)
	if _auto_cli_mode == Mode.HOST:
		call_deferred("start_host", listen_port)
	elif _auto_cli_mode == Mode.CLIENT:
		call_deferred("start_client", target_ip, listen_port)


func _load_network_config() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(USER_CFG_PATH) == OK:
		target_ip = String(cfg.get_value("network", "join_ip", DEFAULT_JOIN_IP))
		listen_port = int(cfg.get_value("network", "port", DEFAULT_PORT))


func _parse_cli_args() -> void:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	var i: int = 0
	while i < all_args.size():
		var arg: String = all_args[i]
		if arg == "--host":
			_auto_cli_mode = Mode.HOST
		elif arg.begins_with("--join="):
			target_ip = arg.substr(7)
			_auto_cli_mode = Mode.CLIENT
		elif arg == "--join":
			_auto_cli_mode = Mode.CLIENT
			if i + 1 < all_args.size() and not all_args[i + 1].begins_with("-"):
				target_ip = all_args[i + 1]
				i += 1
		elif arg.begins_with("--port="):
			listen_port = clampi(int(arg.substr(7)), 1024, 65535)
		i += 1


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("net_host"):
		if mode == Mode.SOLO:
			start_host(listen_port)
		else:
			disconnect_network()
	elif event.is_action_pressed("net_join"):
		if mode == Mode.SOLO:
			start_client(target_ip, listen_port)
		elif mode == Mode.CLIENT:
			disconnect_network()


func is_multiplayer_active() -> bool:
	return mode != Mode.SOLO and multiplayer.has_multiplayer_peer()


func is_server_peer() -> bool:
	return mode == Mode.SOLO or (mode == Mode.HOST and multiplayer.has_multiplayer_peer() and multiplayer.is_server())


func is_client_peer() -> bool:
	return mode == Mode.CLIENT and multiplayer.has_multiplayer_peer() and not multiplayer.is_server()


func get_active_player_count() -> int:
	return peer_slots.size()


func start_host(port: int = DEFAULT_PORT) -> Error:
	disconnect_network()
	listen_port = port
	var enet := ENetMultiplayerPeer.new()
	var err: Error = enet.create_server(port, MAX_CLIENTS)
	if err != OK:
		push_warning("NetworkManager: failed to start ENet host on port %d (%s)" % [port, error_string(err)])
		return err

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = enet
	mode = Mode.HOST
	peer_slots = {1: 0}
	_ensure_local_player_registered(1, 0)
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	print("Phase 6 NetworkManager | HOSTING ENet server on port %d (max 4 players)" % port)
	return OK


func start_client(ip: String = DEFAULT_JOIN_IP, port: int = DEFAULT_PORT) -> Error:
	disconnect_network()
	target_ip = ip if not ip.is_empty() else DEFAULT_JOIN_IP
	listen_port = port
	var enet := ENetMultiplayerPeer.new()
	var err: Error = enet.create_client(target_ip, listen_port)
	if err != OK:
		push_warning("NetworkManager: failed to connect ENet client to %s:%d (%s)" % [target_ip, listen_port, error_string(err)])
		return err

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = enet
	mode = Mode.CLIENT
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	print("Phase 6 NetworkManager | Connecting to %s:%d..." % [target_ip, listen_port])
	return OK


func attach_external_peer(peer: MultiplayerPeer, as_host: bool) -> Error:
	disconnect_network()
	if peer == null:
		return ERR_INVALID_PARAMETER
	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = peer
	if as_host:
		mode = Mode.HOST
		peer_slots = {1: 0}
		_ensure_local_player_registered(1, 0)
	else:
		mode = Mode.CLIENT
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	print("Phase 8 NetworkManager | External MultiplayerPeer attached (as_host=%s)" % str(as_host))
	return OK


func disconnect_network() -> void:
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer = null
	mode = Mode.SOLO
	peer_slots = {1: 0}
	_cleanup_non_local_players()
	_ensure_local_player_registered(1, 0)
	_refresh_comms_consoles()
	mode_changed.emit(mode)


func _connect_multiplayer_signals() -> void:
	if not multiplayer.peer_connected.is_connected(_on_peer_connected):
		multiplayer.peer_connected.connect(_on_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func _on_peer_connected(id: int) -> void:
	if mode != Mode.HOST or not multiplayer.is_server():
		return
	var free_slot: int = _find_free_slot()
	if free_slot < 0:
		return
	peer_slots[id] = free_slot
	_apply_roster_Dictionary(peer_slots)
	_rpc_sync_roster.rpc(peer_slots)

	var r_num: int = int(_main_scene.get("current_round")) if is_instance_valid(_main_scene) else 1
	var r_seed: int = int(_main_scene.get("current_seed")) if is_instance_valid(_main_scene) else 0
	var ext_cnt: int = _game_loop_manager.completed_extractions if is_instance_valid(_game_loop_manager) else 0
	var world_snapshot: Dictionary = _capture_world_interaction_snapshot()
	_rpc_client_bootstrap.rpc_id(id, r_num, r_seed, ext_cnt, peer_slots, world_snapshot)
	print("Phase 6 NetworkManager | Peer %d joined in slot %d" % [id, free_slot])


func _on_peer_disconnected(id: int) -> void:
	if mode == Mode.HOST and multiplayer.is_server():
		var pc: PlayerController = _find_player_by_peer_id(id)
		if is_instance_valid(pc) and is_instance_valid(pc.held_item):
			pc.drop_held_item(false)
		peer_slots.erase(id)
		_apply_roster_Dictionary(peer_slots)
		_rpc_sync_roster.rpc(peer_slots)
		print("Phase 6 NetworkManager | Peer %d disconnected" % id)


func _on_connected_to_server() -> void:
	var my_id: int = multiplayer.get_unique_id()
	print("Phase 6 NetworkManager | Connected to host! Assigned peer_id=%d" % my_id)
	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.peer_id = my_id
		local_pc.name = "Player_%d" % my_id


func _on_connection_failed() -> void:
	print("Phase 6 NetworkManager | Connection to %s:%d failed. Returning to SOLO." % [target_ip, listen_port])
	disconnect_network()


func _on_server_disconnected() -> void:
	print("Phase 6 NetworkManager | Host disconnected. Returning to SOLO.")
	disconnect_network()


func _find_free_slot() -> int:
	var used := [false, false, false, false]
	for p_id: Variant in peer_slots.keys():
		var s: int = int(peer_slots[p_id])
		if s >= 0 and s < 4:
			used[s] = true
	for i: int in range(4):
		if not used[i]:
			return i
	return -1


func _ensure_local_player_registered(p_id: int, slot: int) -> void:
	if not is_instance_valid(_players_root):
		return
	var local_pc: PlayerController = _get_local_player()
	if not is_instance_valid(local_pc):
		return
	local_pc.name = "Player_%d" % p_id
	local_pc.configure_network_role(p_id, slot, true, local_pc.get_crew_color_for_slot(slot))
	if not local_pc.state_changed.is_connected(_on_player_state_changed.bind(local_pc)):
		local_pc.state_changed.connect(_on_player_state_changed.bind(local_pc))


func _cleanup_non_local_players() -> void:
	if not is_instance_valid(_players_root):
		return
	var keep: PlayerController = _get_local_player()
	for child: Node in _players_root.get_children():
		if child is PlayerController and child != keep:
			if is_instance_valid((child as PlayerController).held_item):
				(child as PlayerController).clear_and_free_held_item()
			_players_root.remove_child(child)
			child.free()


func _apply_roster_Dictionary(roster: Dictionary) -> void:
	peer_slots = roster.duplicate()
	if not is_instance_valid(_players_root):
		return
	var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
	var local_pc: PlayerController = _get_local_player()
	var my_slot: int = int(peer_slots.get(my_id, 0))
	if is_instance_valid(local_pc):
		local_pc.name = "Player_%d" % my_id
		local_pc.configure_network_role(my_id, my_slot, true, local_pc.get_crew_color_for_slot(my_slot))
		if not local_pc.state_changed.is_connected(_on_player_state_changed.bind(local_pc)):
			local_pc.state_changed.connect(_on_player_state_changed.bind(local_pc))

	# Remove absent remote players
	for child: Node in _players_root.get_children():
		if child is PlayerController:
			var pc := child as PlayerController
			if pc != local_pc and not peer_slots.has(pc.peer_id):
				if is_instance_valid(pc.held_item):
					pc.drop_held_item(false)
				_players_root.remove_child(pc)
				pc.queue_free()

	# Spawn missing remote players
	for p_var: Variant in peer_slots.keys():
		var p_id: int = int(p_var)
		var slot: int = int(peer_slots[p_var])
		var existing: PlayerController = _find_player_by_peer_id(p_id)
		if is_instance_valid(existing):
			existing.configure_network_role(p_id, slot, p_id == my_id, existing.get_crew_color_for_slot(slot))
			continue
		var spawned := PLAYER_SCENE.instantiate() as PlayerController
		spawned.name = "Player_%d" % p_id
		spawned.is_local_player = (p_id == my_id)
		spawned.peer_id = p_id
		spawned.player_slot = slot
		if is_instance_valid(_main_scene) and _main_scene.get_node_or_null("Props") != null:
			spawned.items_drop_container_path = NodePath("../../Props")
		_players_root.add_child(spawned)
		spawned.configure_network_role(p_id, slot, p_id == my_id, spawned.get_crew_color_for_slot(slot))
		if is_instance_valid(_facility_generator):
			spawned.respawn_for_new_round(_facility_generator.get_player_spawn_transform(slot))
		if not spawned.state_changed.is_connected(_on_player_state_changed.bind(spawned)):
			spawned.state_changed.connect(_on_player_state_changed.bind(spawned))
		if is_instance_valid(_main_scene) and _main_scene.has_method("_apply_stylized_toon_materials"):
			_main_scene.call_deferred("_apply_stylized_toon_materials", spawned)

	_refresh_comms_consoles()


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_roster(roster: Dictionary) -> void:
	_apply_roster_Dictionary(roster)


@rpc("authority", "call_remote", "reliable")
func _rpc_client_bootstrap(
	round_num: int,
	round_seed: int,
	ext_count: int,
	roster: Dictionary,
	world_snapshot: Dictionary
) -> void:
	_apply_roster_Dictionary(roster)
	if is_instance_valid(_game_loop_manager):
		_game_loop_manager.completed_extractions = ext_count
	if is_instance_valid(_main_scene) and _main_scene.has_method("load_round_with_seed"):
		_main_scene.call("load_round_with_seed", round_num, round_seed)
	_apply_world_interaction_snapshot(world_snapshot)


func on_host_round_loaded(round_num: int, round_seed: int, ext_count: int) -> void:
	on_round_loaded()
	if mode == Mode.HOST and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_load_round_seed.rpc(round_num, round_seed, ext_count, peer_slots)


@rpc("authority", "call_remote", "reliable")
func _rpc_load_round_seed(round_num: int, round_seed: int, ext_count: int, roster: Dictionary) -> void:
	_apply_roster_Dictionary(roster)
	if is_instance_valid(_game_loop_manager):
		_game_loop_manager.completed_extractions = ext_count
	if is_instance_valid(_main_scene) and _main_scene.has_method("load_round_with_seed"):
		_main_scene.call("load_round_with_seed", round_num, round_seed)


func on_round_loaded() -> void:
	_index_round_nodes()
	_connect_comms_consoles()
	_refresh_comms_consoles()


func _index_round_nodes() -> void:
	_interactables_by_key.clear()
	_items_by_id.clear()
	if not is_instance_valid(_main_scene):
		return

	var inter_idx: int = 0
	var item_idx: int = 0
	var stack: Array[Node] = [_main_scene]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Interactable:
			if not (cur.get_parent() is PlayerController):
				var key := "i:%d" % inter_idx
				inter_idx += 1
				cur.set_meta("net_key", key)
				_interactables_by_key[key] = cur
		if cur is PickupItem:
			cur.set_meta("net_item_id", item_idx)
			_items_by_id[item_idx] = cur
			item_idx += 1

		var children: Array[Node] = cur.get_children()
		for k: int in range(children.size() - 1, -1, -1):
			stack.append(children[k])


func _connect_comms_consoles() -> void:
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group("coop_comms_consoles"):
		if node is CoopCommsConsole:
			var cons := node as CoopCommsConsole
			if not cons.host_requested.is_connected(_on_comms_host_requested):
				cons.host_requested.connect(_on_comms_host_requested)
			if not cons.join_requested.is_connected(_on_comms_join_requested):
				cons.join_requested.connect(_on_comms_join_requested)
			for area: Node in cons.find_children("*", "Interactable", true, false):
				area.set_meta("local_ui_only", true)


func _refresh_comms_consoles() -> void:
	var occ: Array[bool] = [false, false, false, false]
	for p_var: Variant in peer_slots.keys():
		var s: int = int(peer_slots[p_var])
		if s >= 0 and s < 4:
			occ[s] = true
	if not is_inside_tree() or get_tree() == null:
		return
	for node: Node in get_tree().get_nodes_in_group("coop_comms_consoles"):
		if node is CoopCommsConsole:
			(node as CoopCommsConsole).update_network_status(int(mode), occ)
	crew_roster_changed.emit(occ)


func _on_comms_host_requested() -> void:
	if mode == Mode.SOLO:
		start_host(listen_port)
	else:
		disconnect_network()


func _on_comms_join_requested() -> void:
	if mode == Mode.SOLO:
		start_client(target_ip, listen_port)
	elif mode == Mode.CLIENT:
		disconnect_network()


func _resolve_interactable_key(area: Interactable) -> String:
	if not is_instance_valid(area):
		return ""
	if area.get_parent() is PlayerController:
		var pc := area.get_parent() as PlayerController
		return "revive:%d" % pc.peer_id
	return String(area.get_meta("net_key", ""))


func _find_interactable_by_key(key: String) -> Interactable:
	if key.begins_with("revive:"):
		var target_peer: int = int(key.substr(7))
		var pc: PlayerController = _find_player_by_peer_id(target_peer)
		if is_instance_valid(pc):
			return pc.revive_interactable
		return null
	var node: Variant = _interactables_by_key.get(key, null)
	if node is Interactable and is_instance_valid(node):
		return node as Interactable
	return null


func request_client_interact(area: Interactable, is_hold: bool) -> void:
	if not is_instance_valid(area):
		return
	var local_pc: PlayerController = _get_local_player()
	if area.has_meta("local_ui_only"):
		if is_hold:
			area.complete_hold(local_pc)
		else:
			area.trigger_instant(local_pc)
		return

	var key: String = _resolve_interactable_key(area)
	if key.is_empty():
		return
	if is_client_peer():
		_rpc_request_interact.rpc_id(1, key, is_hold)
	elif is_server_peer() and mode == Mode.HOST:
		_execute_interact_as(1, key, is_hold)
		_rpc_apply_interact.rpc(1, key, is_hold)


func on_host_local_interact(area: Interactable, is_hold: bool) -> void:
	if mode != Mode.HOST or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if not is_instance_valid(area) or area.has_meta("local_ui_only"):
		return
	var key: String = _resolve_interactable_key(area)
	if not key.is_empty() and not multiplayer.get_peers().is_empty():
		_rpc_apply_interact.rpc(1, key, is_hold)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_interact(key: String, is_hold: bool) -> void:
	if not is_server_peer():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	if _execute_interact_as(sender_id, key, is_hold):
		_rpc_apply_interact.rpc(sender_id, key, is_hold)


func _execute_interact_as(actor_peer_id: int, key: String, is_hold: bool) -> bool:
	var area: Interactable = _find_interactable_by_key(key)
	var actor: PlayerController = _find_player_by_peer_id(actor_peer_id)
	if not is_instance_valid(area) or not is_instance_valid(actor):
		return false
	if not area.can_interact():
		return false
	if is_hold:
		area.complete_hold(actor)
	else:
		area.trigger_instant(actor)
	return true


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_interact(actor_peer_id: int, key: String, is_hold: bool) -> void:
	var area: Interactable = _find_interactable_by_key(key)
	if not is_instance_valid(area):
		return
	if area.name == "NewRoundInteractable":
		return
	var actor: PlayerController = _find_player_by_peer_id(actor_peer_id)
	if not is_instance_valid(actor):
		return
	if is_hold:
		area.complete_hold(actor)
	else:
		area.trigger_instant(actor)


func request_client_item_action(action_tag: StringName) -> void:
	if is_client_peer():
		_rpc_request_item_action.rpc_id(1, action_tag)
	elif mode == Mode.HOST and is_server_peer():
		var host_pc: PlayerController = _find_player_by_peer_id(1)
		if is_instance_valid(host_pc):
			host_pc.execute_item_action(action_tag)
			if not multiplayer.get_peers().is_empty():
				_rpc_apply_item_action.rpc(1, action_tag)


func on_host_local_item_action(action_tag: StringName) -> void:
	if mode == Mode.HOST and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not multiplayer.get_peers().is_empty():
		_rpc_apply_item_action.rpc(1, action_tag)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_item_action(action_tag: StringName) -> void:
	if not is_server_peer():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var actor: PlayerController = _find_player_by_peer_id(sender_id)
	if not is_instance_valid(actor):
		return
	actor.execute_item_action(action_tag)
	_rpc_apply_item_action.rpc(sender_id, action_tag)


@rpc("authority", "call_remote", "reliable")
func _rpc_apply_item_action(actor_peer_id: int, action_tag: StringName) -> void:
	var actor: PlayerController = _find_player_by_peer_id(actor_peer_id)
	if is_instance_valid(actor):
		actor.execute_item_action(action_tag)


func request_client_debug_state(state_int: int) -> void:
	if is_client_peer():
		_rpc_request_debug_state.rpc_id(1, state_int)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_debug_state(state_int: int) -> void:
	if not is_server_peer():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	var actor: PlayerController = _find_player_by_peer_id(sender_id)
	if not is_instance_valid(actor):
		return
	if state_int == int(PlayerController.State.RAGDOLL_STUN):
		actor.apply_stun(3.0, Vector3(0.0, 2.0, 2.5))
	elif state_int == int(PlayerController.State.DOWNED):
		actor.enter_downed()
	elif state_int == -1:
		if actor.current_state == PlayerController.State.DOWNED:
			actor.revive()


func _on_player_state_changed(new_state: PlayerController.State, old_state: PlayerController.State, pc: PlayerController) -> void:
	if is_instance_valid(_voice_chat_manager):
		_voice_chat_manager.handle_peer_state_changed(pc, new_state, old_state)

	if mode == Mode.HOST and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and not _host_forced_state_guard:
		if not multiplayer.get_peers().is_empty():
			_rpc_force_player_state.rpc(pc.peer_id, int(new_state), pc.velocity)


@rpc("authority", "call_remote", "reliable")
func _rpc_force_player_state(target_peer_id: int, new_state_int: int, impulse: Vector3) -> void:
	var pc: PlayerController = _find_player_by_peer_id(target_peer_id)
	if not is_instance_valid(pc):
		return
	var next_s := clampi(new_state_int, 0, PlayerController.State.ELIMINATED) as PlayerController.State
	if pc.is_local_player:
		match next_s:
			PlayerController.State.NORMAL:
				if pc.current_state == PlayerController.State.DOWNED:
					pc.revive()
			PlayerController.State.RAGDOLL_STUN:
				pc.apply_stun(3.0, impulse - pc.velocity)
			PlayerController.State.DOWNED:
				pc.enter_downed()
			PlayerController.State.ELIMINATED:
				pc.eliminate_immediately()
	else:
		pc.apply_network_snapshot(pc.global_position, pc.rotation.y, pc.head.rotation.x if is_instance_valid(pc.head) else 0.0, pc.velocity, int(next_s), pc.voice_level, pc.net_radio_transmitting)


func broadcast_parasite_lure(parasite: ParassitaRadio, raw_pcm16: PackedByteArray, seed_val: int) -> void:
	if mode != Mode.HOST or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if multiplayer.get_peers().is_empty() or not is_instance_valid(_entities_root):
		return
	var ent_idx: int = parasite.get_index()
	if ent_idx >= 0:
		_rpc_parasite_lure.rpc(ent_idx, raw_pcm16, seed_val)


@rpc("authority", "call_remote", "reliable")
func _rpc_parasite_lure(ent_idx: int, raw_pcm16: PackedByteArray, seed_val: int) -> void:
	if not is_instance_valid(_entities_root) or ent_idx < 0 or ent_idx >= _entities_root.get_child_count():
		return
	var ent: Node = _entities_root.get_child(ent_idx)
	if ent is ParassitaRadio:
		(ent as ParassitaRadio).play_lure_broadcast(raw_pcm16, seed_val)


func _physics_process(delta: float) -> void:
	if not is_multiplayer_active() or multiplayer.get_peers().is_empty():
		return

	_player_sync_timer += delta
	if _player_sync_timer >= 0.05:
		_player_sync_timer = 0.0
		var local_pc: PlayerController = _get_local_player()
		if is_instance_valid(local_pc):
			var pitch_val: float = local_pc.head.rotation.x if is_instance_valid(local_pc.head) else 0.0
			_rpc_player_motion.rpc(
				local_pc.global_position,
				local_pc.rotation.y,
				pitch_val,
				local_pc.velocity,
				int(local_pc.current_state),
				local_pc.voice_level,
				local_pc.net_radio_transmitting
			)

	if mode == Mode.HOST and multiplayer.is_server():
		_world_sync_timer += delta
		if _world_sync_timer >= 0.066:
			_world_sync_timer = 0.0
			_broadcast_entities_and_loop_state()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_player_motion(
	pos: Vector3,
	yaw: float,
	pitch: float,
	vel: Vector3,
	state_int: int,
	v_level: float,
	radio_tx: bool
) -> void:
	var sender_id: int = multiplayer.get_remote_sender_id()
	var pc: PlayerController = _find_player_by_peer_id(sender_id)
	if is_instance_valid(pc) and not pc.is_local_player:
		pc.apply_network_snapshot(pos, yaw, pitch, vel, state_int, v_level, radio_tx)


func _broadcast_entities_and_loop_state() -> void:
	if is_instance_valid(_entities_root):
		var list: Array[Dictionary] = []
		for i: int in range(_entities_root.get_child_count()):
			var ch: Node = _entities_root.get_child(i)
			if ch is DarkEntityBase:
				var deb := ch as DarkEntityBase
				list.append({
					"i": i,
					"p": deb.global_position,
					"y": deb.rotation.y,
					"v": deb.velocity,
					"s": deb.get_network_state_int(),
					"f": deb.frenzy_mode,
				})
		if not list.is_empty():
			_rpc_sync_entities.rpc(list)

	if is_instance_valid(_game_loop_manager):
		_rpc_sync_game_loop.rpc(
			int(_game_loop_manager.current_phase),
			_game_loop_manager.time_remaining_sec,
			_game_loop_manager.completed_extractions,
			_game_loop_manager._pad_hold_elapsed
		)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_entities(entity_states: Array[Dictionary]) -> void:
	if not is_instance_valid(_entities_root):
		return
	for st: Dictionary in entity_states:
		var idx: int = int(st.get("i", -1))
		if idx < 0 or idx >= _entities_root.get_child_count():
			continue
		var ch: Node = _entities_root.get_child(idx)
		if ch is DarkEntityBase:
			(ch as DarkEntityBase).apply_network_snapshot(
				st.get("p", Vector3.ZERO) as Vector3,
				float(st.get("y", 0.0)),
				st.get("v", Vector3.ZERO) as Vector3,
				int(st.get("s", 0)),
				bool(st.get("f", false))
			)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_sync_game_loop(phase_int: int, time_rem: float, ext_count: int, pad_hold: float) -> void:
	if is_instance_valid(_game_loop_manager):
		_game_loop_manager.apply_network_sync(phase_int, time_rem, ext_count, pad_hold)


func _capture_world_interaction_snapshot() -> Dictionary:
	var levers: Array[bool] = []
	var root_node: Node = _main_scene if is_instance_valid(_main_scene) else (get_tree().current_scene if get_tree() != null else null)
	if root_node != null:
		for node: Node in root_node.find_children("*", "IndustrialLever", true, false):
			if node is IndustrialLever:
				levers.append((node as IndustrialLever).is_on)
	return {"levers": levers}


func _apply_world_interaction_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	var root_node: Node = _main_scene if is_instance_valid(_main_scene) else (get_tree().current_scene if get_tree() != null else null)
	if root_node == null:
		return
	var levers: Array = snap.get("levers", [])
	var idx: int = 0
	for node: Node in root_node.find_children("*", "IndustrialLever", true, false):
		if node is IndustrialLever and idx < levers.size():
			(node as IndustrialLever).set_lever_state(bool(levers[idx]), false)
			idx += 1


func _get_local_player() -> PlayerController:
	if not is_instance_valid(_players_root):
		return null
	for child: Node in _players_root.get_children():
		if child is PlayerController and (child as PlayerController).is_local_player:
			return child as PlayerController
	return null


func _find_player_by_peer_id(p_id: int) -> PlayerController:
	if not is_instance_valid(_players_root):
		return null
	for child: Node in _players_root.get_children():
		if child is PlayerController and (child as PlayerController).peer_id == p_id:
			return child as PlayerController
	return null
