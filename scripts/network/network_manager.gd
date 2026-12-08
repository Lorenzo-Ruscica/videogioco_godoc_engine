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
const LAN_DISCOVERY_PORT: int = 47777
const LAN_DISCOVERY_MAGIC: String = "SOTTO_TENSIONE_LAN_V1"
const CLIENT_CONNECT_TIMEOUT_SEC: float = 12.0

signal mode_changed(new_mode: Mode)
signal crew_roster_changed(slots_occupied: Array[bool])
signal connection_status_changed(state: StringName, message: String)
signal lan_lobbies_updated(lobbies: Array[Dictionary])
signal host_addresses_updated()

var mode: Mode = Mode.SOLO
var listen_port: int = DEFAULT_PORT
var target_ip: String = DEFAULT_JOIN_IP
var peer_slots: Dictionary = {1: 0} # peer_id -> slot 0..3
var is_client_connected: bool = false
var is_client_connecting: bool = false
var upnp_status: StringName = &"idle"
var upnp_external_ip: String = ""
var public_ip_external: String = ""
var online_room_code: String = ""
var online_relay_ready: bool = false
var online_transport_text: String = ""
var is_using_online_peer: bool = false
var _online_peer: OnlineRoomPeer = null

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
var _connect_timeout_timer: float = 0.0
var _host_session_id: String = ""
var _lan_broadcaster: PacketPeerUDP = null
var _lan_broadcast_timer: float = 0.0
var _lan_listener: PacketPeerUDP = null
var _lan_listening: bool = false
var _lan_lobbies: Dictionary = {}
var _lan_cleanup_timer: float = 0.0
var _upnp_thread: Thread = null
var _upnp_mapped_port: int = 0
var _upnp_instance: UPNP = null
var _public_ip_http: HTTPRequest = null
var _public_ip_requested: bool = false
var _suppress_idle_status_once: bool = false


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
	_suppress_idle_status_once = true
	disconnect_network()
	listen_port = port
	var enet := ENetMultiplayerPeer.new()
	var err: Error = enet.create_server(port, MAX_CLIENTS)
	if err != OK:
		push_warning("NetworkManager: failed to start ENet host on port %d (%s)" % [port, error_string(err)])
		connection_status_changed.emit(&"failed", "Porta %d già occupata o non disponibile." % port)
		return err

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = enet
	mode = Mode.HOST
	is_client_connected = false
	is_client_connecting = false
	_host_session_id = "%d_%d" % [Time.get_ticks_usec(), randi()]
	peer_slots = {1: 0}
	_ensure_local_player_registered(1, 0)
	_start_lan_broadcaster()
	_start_upnp_mapping_async(port)
	request_public_ip_lookup()
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	connection_status_changed.emit(&"hosting", "Stanza aperta sulla porta %d" % port)
	print("Phase 6 NetworkManager | HOSTING ENet server on port %d (max 4 players)" % port)
	return OK


func start_client(ip: String = DEFAULT_JOIN_IP, port: int = DEFAULT_PORT) -> Error:
	_suppress_idle_status_once = true
	disconnect_network()
	target_ip = ip.strip_edges() if not ip.strip_edges().is_empty() else DEFAULT_JOIN_IP
	listen_port = port
	var enet := ENetMultiplayerPeer.new()
	var err: Error = enet.create_client(target_ip, listen_port)
	if err != OK:
		push_warning("NetworkManager: failed to connect ENet client to %s:%d (%s)" % [target_ip, listen_port, error_string(err)])
		connection_status_changed.emit(&"failed", "Indirizzo non valido: %s:%d" % [target_ip, listen_port])
		return err

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = enet
	mode = Mode.CLIENT
	is_client_connected = false
	is_client_connecting = true
	_connect_timeout_timer = CLIENT_CONNECT_TIMEOUT_SEC
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	connection_status_changed.emit(&"connecting", "Connessione a %s:%d..." % [target_ip, listen_port])
	print("Phase 6 NetworkManager | Connecting to %s:%d..." % [target_ip, listen_port])
	return OK


func attach_external_peer(peer: MultiplayerPeer, as_host: bool) -> Error:
	_suppress_idle_status_once = true
	disconnect_network()
	if peer == null:
		return ERR_INVALID_PARAMETER
	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = peer
	if as_host:
		mode = Mode.HOST
		is_client_connected = false
		is_client_connecting = false
		peer_slots = {1: 0}
		_ensure_local_player_registered(1, 0)
	else:
		mode = Mode.CLIENT
		is_client_connected = false
		is_client_connecting = true
		_connect_timeout_timer = CLIENT_CONNECT_TIMEOUT_SEC
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	connection_status_changed.emit(&"hosting" if as_host else &"connecting", "Steam P2P attivo" if as_host else "Connessione Steam P2P...")
	print("Phase 8 NetworkManager | External MultiplayerPeer attached (as_host=%s)" % str(as_host))
	return OK


func start_online_host() -> Error:
	_suppress_idle_status_once = true
	disconnect_network()
	var lan_ips: Array[String] = _collect_real_lan_and_vpn_ips()
	var peer := OnlineRoomPeer.new()
	var err: Error = peer.create_host(MAX_CLIENTS, lan_ips)
	if err != OK:
		connection_status_changed.emit(&"failed", "Impossibile avviare la stanza online.")
		return err

	_online_peer = peer
	is_using_online_peer = true
	online_room_code = peer.room_code
	online_relay_ready = false
	online_transport_text = "CONNESSIONE CLOUD..."
	peer.room_ready.connect(_on_online_room_ready)
	peer.transport_status_changed.connect(_on_online_transport_status)

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	is_client_connected = false
	is_client_connecting = false
	_host_session_id = "%d_%d" % [Time.get_ticks_usec(), randi()]
	peer_slots = {1: 0}
	_ensure_local_player_registered(1, 0)
	_start_lan_broadcaster()
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	connection_status_changed.emit(&"hosting", "Apertura stanza online %s..." % online_room_code)
	print("Phase 8 NetworkManager | HOSTING OnlineRoomPeer (%s)" % online_room_code)
	return OK


func start_online_client(room_code_or_token: String) -> Error:
	_suppress_idle_status_once = true
	disconnect_network()
	var token6: String = room_code_or_token.strip_edges().to_upper()
	if token6.begins_with("ST-"):
		token6 = token6.substr(3)
	var lan_ips: Array[String] = _collect_real_lan_and_vpn_ips()
	var peer := OnlineRoomPeer.new()
	var err: Error = peer.create_client(token6, lan_ips)
	if err != OK:
		var reason: String = peer.failure_reason if not peer.failure_reason.is_empty() else "Codice stanza non valido."
		connection_status_changed.emit(&"failed", reason)
		return err

	_online_peer = peer
	is_using_online_peer = true
	online_room_code = peer.room_code
	online_relay_ready = false
	online_transport_text = "CONNESSIONE CLOUD..."
	peer.transport_status_changed.connect(_on_online_transport_status)

	_connect_multiplayer_signals()
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	is_client_connected = false
	is_client_connecting = true
	_connect_timeout_timer = CLIENT_CONNECT_TIMEOUT_SEC
	target_ip = online_room_code
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	connection_status_changed.emit(&"connecting", "Ingresso nella stanza %s" % online_room_code)
	print("Phase 8 NetworkManager | Connecting via OnlineRoomPeer to %s..." % online_room_code)
	return OK


func join_from_decoded(decoded: Dictionary) -> Error:
	if String(decoded.get("mode", "direct")) == "online":
		return start_online_client(String(decoded.get("room_token", decoded.get("room_code", ""))))
	return start_client(String(decoded.get("ip", DEFAULT_JOIN_IP)), int(decoded.get("port", DEFAULT_PORT)))


func _on_online_room_ready(code: String) -> void:
	online_room_code = code
	online_relay_ready = true
	host_addresses_updated.emit()
	connection_status_changed.emit(&"hosting", "Stanza pronta: %s" % code)
	print("Phase 8 NetworkManager | OnlineRoomPeer READY -> %s" % code)


func _on_online_transport_status(status_text: String, _direct_udp_count: int) -> void:
	online_transport_text = status_text
	if _online_peer != null:
		online_room_code = _online_peer.room_code
		online_relay_ready = _online_peer.is_relay_connected
	host_addresses_updated.emit()


func disconnect_network() -> void:
	_stop_lan_broadcaster()
	_cleanup_upnp_mapping()
	if _online_peer != null:
		_online_peer.close()
	if multiplayer.has_multiplayer_peer():
		multiplayer.multiplayer_peer = null
	_online_peer = null
	is_using_online_peer = false
	online_room_code = ""
	online_relay_ready = false
	online_transport_text = ""
	mode = Mode.SOLO
	is_client_connected = false
	is_client_connecting = false
	_connect_timeout_timer = 0.0
	_host_session_id = ""
	peer_slots = {1: 0}
	_cleanup_non_local_players()
	_ensure_local_player_registered(1, 0)
	_refresh_comms_consoles()
	mode_changed.emit(mode)
	if _suppress_idle_status_once:
		_suppress_idle_status_once = false
	else:
		connection_status_changed.emit(&"idle", "Modalità solo (offline)")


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
	is_client_connected = true
	is_client_connecting = false
	_connect_timeout_timer = 0.0
	var my_id: int = multiplayer.get_unique_id()
	print("Phase 6 NetworkManager | Connected to host! Assigned peer_id=%d" % my_id)
	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.peer_id = my_id
		local_pc.name = "Player_%d" % my_id
	connection_status_changed.emit(&"connected", "Connesso alla squadra (%s)" % target_ip)


func _on_connection_failed() -> void:
	call_deferred("_handle_connection_failed_deferred")


func _handle_connection_failed_deferred() -> void:
	var failed_addr: String = online_room_code if is_using_online_peer else ("%s:%d" % [target_ip, listen_port])
	var reason: String = _online_peer.failure_reason if (is_using_online_peer and _online_peer != null and not _online_peer.failure_reason.is_empty()) else ""
	print("Phase 6 NetworkManager | Connection to %s failed. Returning to SOLO." % failed_addr)
	_suppress_idle_status_once = true
	disconnect_network()
	var msg: String = reason if not reason.is_empty() else ("Impossibile raggiungere %s. Verifica che il tuo amico abbia la stanza aperta." % failed_addr)
	connection_status_changed.emit(&"failed", msg)


func _on_server_disconnected() -> void:
	call_deferred("_handle_server_disconnected_deferred")


func _handle_server_disconnected_deferred() -> void:
	print("Phase 6 NetworkManager | Host disconnected. Returning to SOLO.")
	_suppress_idle_status_once = true
	disconnect_network()
	connection_status_changed.emit(&"disconnected", "L'Host ha chiuso la stanza.")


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
		start_online_host()
	else:
		disconnect_network()


func _on_comms_join_requested() -> void:
	if mode == Mode.SOLO:
		var decoded: Dictionary = SteamLobbyManager.decode_room_code(target_ip)
		if bool(decoded.get("valid", false)):
			join_from_decoded(decoded)
		else:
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


func _exit_tree() -> void:
	stop_lan_discovery()
	_stop_lan_broadcaster()
	_cleanup_upnp_mapping()


func _process(delta: float) -> void:
	# Online peer fast failure guard (e.g. JOIN_REJECT / unreachable broker)
	if is_using_online_peer and _online_peer != null and mode == Mode.CLIENT and is_client_connecting and not is_client_connected:
		if _online_peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED:
			var err_msg: String = _online_peer.failure_reason if not _online_peer.failure_reason.is_empty() else "Impossibile entrare nella stanza."
			_suppress_idle_status_once = true
			disconnect_network()
			connection_status_changed.emit(&"failed", err_msg)
			return

	# Client connection timeout guard so UI never hangs indefinitely
	if mode == Mode.CLIENT and is_client_connecting and not is_client_connected:
		_connect_timeout_timer -= delta
		if _connect_timeout_timer <= 0.0:
			var timed_out_addr: String = online_room_code if is_using_online_peer else ("%s:%d" % [target_ip, listen_port])
			print("Phase 6 NetworkManager | Connection timeout to %s" % timed_out_addr)
			_suppress_idle_status_once = true
			disconnect_network()
			connection_status_changed.emit(&"failed", "Tempo scaduto (%s). Verifica che il tuo amico abbia aperto la stanza." % timed_out_addr)

	# Host LAN beacon broadcast
	if mode == Mode.HOST and _lan_broadcaster != null:
		_lan_broadcast_timer -= delta
		if _lan_broadcast_timer <= 0.0:
			_lan_broadcast_timer = 1.0
			_send_lan_beacon()

	# Client LAN discovery polling & stale lobby cleanup
	if _lan_listening and _lan_listener != null:
		_poll_lan_listener()
		_lan_cleanup_timer += delta
		if _lan_cleanup_timer >= 1.0:
			_lan_cleanup_timer = 0.0
			_prune_stale_lan_lobbies()


func get_host_address_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	var seen: Dictionary = {}

	# 0. Zero-config Cloud + STUN UDP P2P room code (works through CGNAT, MAP-E, Iliad, no UPnP)
	if is_using_online_peer:
		options.append({
			"tag": &"cloud",
			"label": "INTERNET & WI-FI",
			"code": online_room_code,
			"ip": online_transport_text if not online_transport_text.is_empty() else "CLOUD + P2P",
			"hint": "Funziona subito da case/operatori diversi (Iliad, Fastweb, TIM, Hotspot) senza aprire porte sul router!",
		})

	# 1. UPnP external IP (direct Internet co-op without manual port forwarding)
	if upnp_status == &"mapped" and _is_valid_ipv4(upnp_external_ip) and not seen.has(upnp_external_ip):
		seen[upnp_external_ip] = true
		options.append({
			"tag": &"upnp",
			"label": "INTERNET (AUTOMATICO)",
			"ip": upnp_external_ip,
			"hint": "UPnP attivo sul router: il tuo amico può entrare da casa sua con questo codice!",
		})

	# 2. Local VPN / Real LAN / Virtual Bridge IPv4 addresses
	var vpn_ips: Array[String] = []
	var lan_ips: Array[String] = []
	var virt_ips: Array[String] = []
	for raw_addr: String in IP.get_local_addresses():
		var ip_s: String = raw_addr.strip_edges()
		if not _is_valid_ipv4(ip_s):
			continue
		if ip_s.begins_with("127.") or ip_s.begins_with("169.254.") or ip_s == "0.0.0.0":
			continue
		if _is_virtual_bridge_ipv4(ip_s):
			if not virt_ips.has(ip_s):
				virt_ips.append(ip_s)
		elif _is_vpn_ipv4(ip_s):
			if not vpn_ips.has(ip_s):
				vpn_ips.append(ip_s)
		else:
			if not lan_ips.has(ip_s):
				lan_ips.append(ip_s)

	for vpn_ip: String in vpn_ips:
		if not seen.has(vpn_ip):
			seen[vpn_ip] = true
			options.append({
				"tag": &"vpn",
				"label": "VPN (TAILSCALE / RADMIN)",
				"ip": vpn_ip,
				"hint": "Perfetto a distanza: entrambi dovete avere la VPN attiva (es. Tailscale o Radmin).",
			})

	for lan_ip: String in lan_ips:
		if not seen.has(lan_ip):
			seen[lan_ip] = true
			options.append({
				"tag": &"lan",
				"label": "WI-FI / RETE LOCALE",
				"ip": lan_ip,
				"hint": "Funziona subito sulla stessa rete Wi-Fi/LAN (oppure il tuo amico ti vede in automatico).",
			})

	# 3. Public IP fallback (only when hosting direct ENet without UPnP)
	if not is_using_online_peer:
		var pub_ip: String = public_ip_external if _is_valid_ipv4(public_ip_external) else (upnp_external_ip if _is_valid_ipv4(upnp_external_ip) else "")
		if not pub_ip.is_empty() and not seen.has(pub_ip):
			seen[pub_ip] = true
			options.append({
				"tag": &"public",
				"label": "INTERNET (IP PUBBLICO)",
				"ip": pub_ip,
				"hint": "Richiede porta %d UDP aperta sul router. Senza toccare il router, usa Tailscale gratis." % listen_port,
			})

	if options.is_empty() and not virt_ips.is_empty():
		options.append({
			"tag": &"lan",
			"label": "RETE VIRTUALE",
			"ip": virt_ips[0],
			"hint": "Scheda virtuale (es. VirtualBox/WSL).",
		})

	if options.is_empty():
		options.append({
			"tag": &"local",
			"label": "SOLO QUESTO PC",
			"ip": DEFAULT_JOIN_IP,
			"hint": "Nessuna rete Wi-Fi/LAN rilevata: funziona solo tra finestre sullo stesso PC.",
		})

	return options


func _collect_real_lan_and_vpn_ips() -> Array[String]:
	var res: Array[String] = []
	for raw_addr: String in IP.get_local_addresses():
		var ip_s: String = raw_addr.strip_edges()
		if not _is_valid_ipv4(ip_s):
			continue
		if ip_s.begins_with("127.") or ip_s.begins_with("169.254.") or ip_s == "0.0.0.0" or _is_virtual_bridge_ipv4(ip_s):
			continue
		if not res.has(ip_s):
			res.append(ip_s)
	return res


func _is_virtual_bridge_ipv4(ip_s: String) -> bool:
	# VirtualBox Host-Only (192.168.56.x), libvirt (192.168.122.x), Docker/WSL gateways (172.17..31.x.1)
	if ip_s.begins_with("192.168.56.") or ip_s.begins_with("192.168.122."):
		return true
	var parts: PackedStringArray = ip_s.split(".")
	if parts.size() == 4 and int(parts[0]) == 172:
		var b1: int = int(parts[1])
		if b1 >= 17 and b1 <= 31 and int(parts[3]) == 1:
			return true
	return false


func get_best_host_ip() -> String:
	var opts: Array[Dictionary] = get_host_address_options()
	if not opts.is_empty():
		return String(opts[0].get("ip", DEFAULT_JOIN_IP))
	return DEFAULT_JOIN_IP


func _get_primary_lan_ip() -> String:
	for opt: Dictionary in get_host_address_options():
		var t: StringName = opt.get("tag", &"") as StringName
		if t == &"lan" or t == &"vpn":
			return String(opt.get("ip", DEFAULT_JOIN_IP))
	return get_best_host_ip()


func _is_valid_ipv4(ip_s: String) -> bool:
	if ip_s.find(":") != -1:
		return false
	var parts: PackedStringArray = ip_s.split(".")
	if parts.size() != 4:
		return false
	for p: String in parts:
		if p.is_empty() or not p.is_valid_int():
			return false
		var v: int = int(p)
		if v < 0 or v > 255:
			return false
	return true


func _is_vpn_ipv4(ip_s: String) -> bool:
	var parts: PackedStringArray = ip_s.split(".")
	if parts.size() != 4:
		return false
	var b0: int = int(parts[0])
	var b1: int = int(parts[1])
	# Tailscale / CGNAT 100.64.0.0/10
	if b0 == 100 and b1 >= 64 and b1 <= 127:
		return true
	# Radmin VPN (26.x.x.x) & Hamachi (25.x.x.x)
	if b0 == 26 or b0 == 25:
		return true
	return false


func _get_local_host_name() -> String:
	var slm: Node = get_tree().get_first_node_in_group("steam_lobby_manager") if get_tree() != null else null
	if slm != null and bool(slm.get("is_steam_initialized")):
		var persona: String = String(slm.get("steam_persona_name")).strip_edges()
		if not persona.is_empty():
			return persona
	var env_user: String = OS.get_environment("USER").strip_edges()
	if env_user.is_empty():
		env_user = OS.get_environment("USERNAME").strip_edges()
	if not env_user.is_empty():
		return env_user.to_upper()
	return "OPERATORE"


func start_lan_discovery() -> void:
	if _lan_listening:
		lan_lobbies_updated.emit(get_discovered_lan_lobbies())
		return
	_lan_lobbies.clear()
	_lan_listener = PacketPeerUDP.new()
	var err: Error = _lan_listener.bind(LAN_DISCOVERY_PORT, "0.0.0.0")
	if err != OK:
		_lan_listener.close()
		_lan_listener = null
		_lan_listening = false
		return
	_lan_listening = true
	_lan_cleanup_timer = 0.0
	lan_lobbies_updated.emit(get_discovered_lan_lobbies())


func stop_lan_discovery() -> void:
	_lan_listening = false
	if _lan_listener != null:
		_lan_listener.close()
		_lan_listener = null
	_lan_lobbies.clear()


func get_discovered_lan_lobbies() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for key: Variant in _lan_lobbies.keys():
		var item: Variant = _lan_lobbies[key]
		if item is Dictionary:
			result.append((item as Dictionary).duplicate())
	return result


func _start_lan_broadcaster() -> void:
	_stop_lan_broadcaster()
	_lan_broadcaster = PacketPeerUDP.new()
	_lan_broadcaster.set_broadcast_enabled(true)
	_lan_broadcast_timer = 0.15


func _stop_lan_broadcaster() -> void:
	if _lan_broadcaster != null:
		_lan_broadcaster.close()
		_lan_broadcaster = null


func _send_lan_beacon() -> void:
	if _lan_broadcaster == null or mode != Mode.HOST:
		return
	var r_num: int = int(_main_scene.get("current_round")) if is_instance_valid(_main_scene) else 1
	var lan_ips: Array[String] = _collect_real_lan_and_vpn_ips()
	var lan_ip: String = lan_ips[0] if not lan_ips.is_empty() else _get_primary_lan_ip()
	var payload: Dictionary = {
		"magic": LAN_DISCOVERY_MAGIC,
		"session_id": _host_session_id,
		"host_name": _get_local_host_name(),
		"ip": lan_ip,
		"port": listen_port,
		"room_code": online_room_code if is_using_online_peer else "",
		"players": peer_slots.size(),
		"max_players": MAX_CLIENTS + 1,
		"round": r_num,
	}
	var bytes: PackedByteArray = JSON.stringify(payload).to_utf8_buffer()
	_lan_broadcaster.set_dest_address("255.255.255.255", LAN_DISCOVERY_PORT)
	_lan_broadcaster.put_packet(bytes)
	# Directed subnet broadcasts ensure delivery even with VirtualBox/WSL virtual adapters
	for lip: String in lan_ips:
		var parts: PackedStringArray = lip.split(".")
		if parts.size() == 4:
			var sub_bcast: String = "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			_lan_broadcaster.set_dest_address(sub_bcast, LAN_DISCOVERY_PORT)
			_lan_broadcaster.put_packet(bytes)
	# Also unicast to localhost so 2 instances on the same PC discover each other seamlessly
	_lan_broadcaster.set_dest_address("127.0.0.1", LAN_DISCOVERY_PORT)
	_lan_broadcaster.put_packet(bytes)


func _poll_lan_listener() -> void:
	if _lan_listener == null:
		return
	var changed: bool = false
	var now_sec: float = float(Time.get_ticks_msec()) * 0.001
	while _lan_listener.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _lan_listener.get_packet()
		var sender_ip: String = _lan_listener.get_packet_ip()
		var txt: String = pkt.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(txt)
		if not (parsed is Dictionary):
			continue
		var data := parsed as Dictionary
		if String(data.get("magic", "")) != LAN_DISCOVERY_MAGIC:
			continue
		var sid: String = String(data.get("session_id", ""))
		if sid.is_empty() or (mode == Mode.HOST and sid == _host_session_id):
			continue
		var advertised_ip: String = String(data.get("ip", "")).strip_edges()
		var connect_ip: String = sender_ip if _is_valid_ipv4(sender_ip) and not sender_ip.begins_with("127.") else advertised_ip
		if connect_ip.is_empty() or not _is_valid_ipv4(connect_ip):
			connect_ip = sender_ip if _is_valid_ipv4(sender_ip) else DEFAULT_JOIN_IP
		var entry: Dictionary = {
			"session_id": sid,
			"host_name": String(data.get("host_name", "SQUADRA")),
			"ip": connect_ip,
			"port": clampi(int(data.get("port", DEFAULT_PORT)), 1024, 65535),
			"room_code": String(data.get("room_code", "")),
			"players": clampi(int(data.get("players", 1)), 1, MAX_CLIENTS + 1),
			"max_players": clampi(int(data.get("max_players", MAX_CLIENTS + 1)), 2, 4),
			"round": maxi(int(data.get("round", 1)), 1),
			"last_seen": now_sec,
		}
		var prev: Variant = _lan_lobbies.get(sid, null)
		if prev == null or not (prev is Dictionary) or int((prev as Dictionary).get("players", -1)) != int(entry["players"]) or String((prev as Dictionary).get("ip", "")) != connect_ip or String((prev as Dictionary).get("room_code", "")) != String(entry["room_code"]):
			changed = true
		_lan_lobbies[sid] = entry
	if changed:
		lan_lobbies_updated.emit(get_discovered_lan_lobbies())


func _prune_stale_lan_lobbies() -> void:
	var now_sec: float = float(Time.get_ticks_msec()) * 0.001
	var removed: bool = false
	for sid: Variant in _lan_lobbies.keys().duplicate():
		var item: Dictionary = _lan_lobbies[sid]
		if now_sec - float(item.get("last_seen", 0.0)) > 4.0:
			_lan_lobbies.erase(sid)
			removed = true
	if removed:
		lan_lobbies_updated.emit(get_discovered_lan_lobbies())


func _start_upnp_mapping_async(port: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_cleanup_upnp_mapping()
	upnp_status = &"searching"
	upnp_external_ip = ""
	host_addresses_updated.emit()
	_upnp_thread = Thread.new()
	var err: Error = _upnp_thread.start(_upnp_worker.bind(port))
	if err != OK:
		_upnp_thread = null
		upnp_status = &"unavailable"
		host_addresses_updated.emit()


func _upnp_worker(port: int) -> void:
	var upnp := UPNP.new()
	var disc: int = upnp.discover(1200, 2, "InternetGatewayDevice")
	var mapped: bool = false
	var ext_ip: String = ""
	if disc == UPNP.UPNP_RESULT_SUCCESS and upnp.get_device_count() > 0:
		var gw: UPNPDevice = upnp.get_gateway()
		if gw != null and gw.is_valid_gateway():
			var map_res: int = upnp.add_port_mapping(port, port, "SottoTensioneCoop", "UDP", 0)
			ext_ip = upnp.query_external_address().strip_edges()
			if map_res == UPNP.UPNP_RESULT_SUCCESS and _is_valid_ipv4(ext_ip):
				mapped = true
	call_deferred("_on_upnp_finished", mapped, ext_ip, port, upnp if mapped else null)


func _on_upnp_finished(mapped: bool, ext_ip: String, port: int, upnp_obj: UPNP) -> void:
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
	_upnp_thread = null

	if not is_inside_tree() or mode != Mode.HOST:
		if upnp_obj != null and mapped:
			upnp_obj.delete_port_mapping(port, "UDP")
		return

	if mapped:
		_upnp_instance = upnp_obj
		_upnp_mapped_port = port
		upnp_external_ip = ext_ip
		upnp_status = &"mapped"
		print("Phase 8 NetworkManager | UPnP UDP:%d mapped! External IP: %s" % [port, ext_ip])
	else:
		if _is_valid_ipv4(ext_ip):
			upnp_external_ip = ext_ip
		upnp_status = &"unavailable"
	host_addresses_updated.emit()


func _cleanup_upnp_mapping() -> void:
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
	_upnp_thread = null
	if _upnp_instance != null and _upnp_mapped_port > 0:
		_upnp_instance.delete_port_mapping(_upnp_mapped_port, "UDP")
	_upnp_instance = null
	_upnp_mapped_port = 0
	upnp_status = &"idle"


func request_public_ip_lookup() -> void:
	if DisplayServer.get_name() == "headless" or _public_ip_requested or not public_ip_external.is_empty():
		return
	if not is_inside_tree():
		return
	_public_ip_requested = true
	if not is_instance_valid(_public_ip_http):
		_public_ip_http = HTTPRequest.new()
		_public_ip_http.name = "PublicIpLookup"
		_public_ip_http.timeout = 3.5
		add_child(_public_ip_http)
		_public_ip_http.request_completed.connect(_on_public_ip_response)
	var err: Error = _public_ip_http.request("https://api.ipify.org")
	if err != OK:
		_public_ip_requested = false


func _on_public_ip_response(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var ip_s: String = body.get_string_from_utf8().strip_edges()
		if _is_valid_ipv4(ip_s):
			public_ip_external = ip_s
			host_addresses_updated.emit()
