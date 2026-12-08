class_name SteamLobbyManager
extends Node

signal steam_status_changed(initialized: bool, status_text: String)
signal lobby_joined_ok(lobby_id: int, is_host: bool)
signal lobby_list_updated(lobbies: Array[Dictionary])

const DEFAULT_TEST_APP_ID: int = 480
const MAX_LOBBY_MEMBERS: int = 4

var is_steam_available: bool = false
var is_steam_initialized: bool = false
var has_steam_p2p_peer: bool = false
var current_lobby_id: int = 0
var is_lobby_owner: bool = false
var steam_persona_name: String = "OPERATORE"
var status_message: String = "STEAM OFFLINE · ENET DIRETTO"

var _steam: Object = null
var _network_manager: NetworkManager = null
var _cli_connect_lobby_id: int = 0


func _ready() -> void:
	add_to_group("steam_lobby_manager")
	_parse_steam_cli_args()
	_detect_and_init_steam()


func configure(network_manager: NetworkManager) -> void:
	_network_manager = network_manager
	if is_steam_initialized and _cli_connect_lobby_id > 0:
		call_deferred("join_steam_lobby", _cli_connect_lobby_id)


func _parse_steam_cli_args() -> void:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	for i: int in range(all_args.size()):
		if all_args[i] == "+connect_lobby" and i + 1 < all_args.size():
			_cli_connect_lobby_id = int(all_args[i + 1])


func _detect_and_init_steam() -> void:
	is_steam_available = Engine.has_singleton("Steam")
	has_steam_p2p_peer = ClassDB.class_exists(&"SteamMultiplayerPeer")
	if not is_steam_available:
		is_steam_initialized = false
		status_message = "MODALITÀ LAN/ENET (STEAM SDK NON CARICATO)"
		steam_status_changed.emit(false, status_message)
		return

	_steam = Engine.get_singleton("Steam")
	var init_res: Variant = _steam.call("steamInitEx", DEFAULT_TEST_APP_ID, true)
	var status_code: int = -1
	if init_res is Dictionary:
		status_code = int((init_res as Dictionary).get("status", -1))
	elif init_res is bool:
		status_code = 0 if bool(init_res) else 1

	is_steam_initialized = (status_code == 0 or status_code == 1)
	if not is_steam_initialized:
		status_message = "STEAM DISCONNESSO · FALLBACK ENET"
		steam_status_changed.emit(false, status_message)
		return

	if _steam.has_method("getPersonaName"):
		steam_persona_name = String(_steam.call("getPersonaName"))
	_connect_steam_signals()
	status_message = "STEAM ATTIVO: %s" % steam_persona_name
	steam_status_changed.emit(true, status_message)


func _connect_steam_signals() -> void:
	if _steam == null:
		return
	if _steam.has_signal("lobby_created") and not _steam.is_connected("lobby_created", _on_steam_lobby_created):
		_steam.connect("lobby_created", _on_steam_lobby_created)
	if _steam.has_signal("lobby_joined") and not _steam.is_connected("lobby_joined", _on_steam_lobby_joined):
		_steam.connect("lobby_joined", _on_steam_lobby_joined)
	if _steam.has_signal("lobby_match_list") and not _steam.is_connected("lobby_match_list", _on_steam_lobby_match_list):
		_steam.connect("lobby_match_list", _on_steam_lobby_match_list)
	if _steam.has_signal("join_requested") and not _steam.is_connected("join_requested", _on_steam_join_requested):
		_steam.connect("join_requested", _on_steam_join_requested)


func _process(_delta: float) -> void:
	if is_steam_initialized and _steam != null and _steam.has_method("run_callbacks"):
		_steam.call("run_callbacks")


func create_steam_lobby(max_members: int = MAX_LOBBY_MEMBERS, public_lobby: bool = true) -> void:
	if not is_steam_initialized or _steam == null:
		# Fallback cleanly onto zero-config OnlineRoomPeer Host
		if is_instance_valid(_network_manager):
			_network_manager.start_online_host()
		return
	var lobby_type: int = 2 if public_lobby else 1 # LOBBY_TYPE_PUBLIC=2, FRIENDS_ONLY=1
	if _steam.has_method("createLobby"):
		_steam.call("createLobby", lobby_type, clampi(max_members, 2, 4))


func join_steam_lobby(lobby_id: int) -> void:
	if not is_steam_initialized or _steam == null or lobby_id <= 0:
		return
	if _steam.has_method("joinLobby"):
		_steam.call("joinLobby", lobby_id)


func leave_steam_lobby() -> void:
	if is_steam_initialized and _steam != null and current_lobby_id > 0:
		if _steam.has_method("leaveLobby"):
			_steam.call("leaveLobby", current_lobby_id)
	current_lobby_id = 0
	is_lobby_owner = false


func request_public_lobbies() -> void:
	if not is_steam_initialized or _steam == null:
		lobby_list_updated.emit([])
		return
	if _steam.has_method("addRequestLobbyListStringFilter"):
		_steam.call("addRequestLobbyListStringFilter", "game", "sotto_tensione", 0)
	if _steam.has_method("requestLobbyList"):
		_steam.call("requestLobbyList")


func open_invite_overlay() -> bool:
	if is_steam_initialized and _steam != null and current_lobby_id > 0:
		if _steam.has_method("activateGameOverlayInviteDialog"):
			_steam.call("activateGameOverlayInviteDialog", current_lobby_id)
			return true
	# Copy room code when Steam overlay is not active
	if is_instance_valid(_network_manager):
		var code: String = _network_manager.online_room_code if (_network_manager.is_using_online_peer and not _network_manager.online_room_code.is_empty()) else encode_room_code(_network_manager.get_best_host_ip(), _network_manager.listen_port)
		if DisplayServer.get_name() != "headless":
			DisplayServer.clipboard_set(code)
			if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD_PRIMARY):
				DisplayServer.clipboard_set_primary(code)
		status_message = "CODICE COPIATO: %s" % code
		steam_status_changed.emit(is_steam_initialized, status_message)
	return false


func _on_steam_lobby_created(connect_result: int, lobby_id: int) -> void:
	if connect_result != 1:
		status_message = "ERRORE CREAZIONE LOBBY STEAM (%d)" % connect_result
		steam_status_changed.emit(is_steam_initialized, status_message)
		return
	current_lobby_id = lobby_id
	is_lobby_owner = true
	if _steam != null and _steam.has_method("setLobbyData"):
		_steam.call("setLobbyData", lobby_id, "game", "sotto_tensione")
		_steam.call("setLobbyData", lobby_id, "name", "%s - Squadra" % steam_persona_name)
		if is_instance_valid(_network_manager):
			_steam.call("setLobbyData", lobby_id, "host_ip", _network_manager.get_best_host_ip())
			_steam.call("setLobbyData", lobby_id, "host_port", str(_network_manager.listen_port))

	_start_peer_for_lobby(true, lobby_id)
	lobby_joined_ok.emit(lobby_id, true)


func _on_steam_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != 1:
		status_message = "INGRESSO LOBBY STEAM FALLITO (%d)" % response
		steam_status_changed.emit(is_steam_initialized, status_message)
		return
	current_lobby_id = lobby_id
	if _steam != null and _steam.has_method("getLobbyOwner") and _steam.has_method("getSteamID"):
		is_lobby_owner = (int(_steam.call("getLobbyOwner", lobby_id)) == int(_steam.call("getSteamID")))
	if not is_lobby_owner:
		_start_peer_for_lobby(false, lobby_id)
	lobby_joined_ok.emit(lobby_id, is_lobby_owner)


func _start_peer_for_lobby(as_host: bool, lobby_id: int) -> void:
	if not is_instance_valid(_network_manager):
		return
	if has_steam_p2p_peer:
		var peer_obj: Variant = ClassDB.instantiate(&"SteamMultiplayerPeer")
		if peer_obj is MultiplayerPeer:
			var err: Error = OK
			if as_host and peer_obj.has_method("create_host"):
				err = int(peer_obj.call("create_host", 0)) as Error
			elif not as_host and _steam != null and _steam.has_method("getLobbyOwner") and peer_obj.has_method("create_client"):
				var owner_steam_id: int = int(_steam.call("getLobbyOwner", lobby_id))
				err = int(peer_obj.call("create_client", owner_steam_id, 0)) as Error
			if err == OK:
				_network_manager.attach_external_peer(peer_obj as MultiplayerPeer, as_host)
				status_message = "STEAM P2P CONNESSO (LOBBY %d)" % lobby_id
				steam_status_changed.emit(true, status_message)
				return

	# Fallback ENet via Steam lobby metadata
	if as_host:
		_network_manager.start_host(_network_manager.listen_port)
	elif _steam != null and _steam.has_method("getLobbyData"):
		var ip: String = String(_steam.call("getLobbyData", lobby_id, "host_ip"))
		var port_s: String = String(_steam.call("getLobbyData", lobby_id, "host_port"))
		var p: int = int(port_s) if not port_s.is_empty() else NetworkManager.DEFAULT_PORT
		_network_manager.start_client(ip if not ip.is_empty() else "127.0.0.1", p)


func _on_steam_lobby_match_list(lobbies: Array) -> void:
	var result: Array[Dictionary] = []
	for lid_v: Variant in lobbies:
		var lid: int = int(lid_v)
		var l_name: String = "LOBBY %d" % lid
		if _steam != null and _steam.has_method("getLobbyData"):
			var custom: String = String(_steam.call("getLobbyData", lid, "name"))
			if not custom.is_empty():
				l_name = custom
		result.append({"id": lid, "name": l_name})
	lobby_list_updated.emit(result)


func _on_steam_join_requested(lobby_id: int, _friend_id: int) -> void:
	join_steam_lobby(lobby_id)


static func encode_room_code(ip: String, port: int = NetworkManager.DEFAULT_PORT) -> String:
	var parts: PackedStringArray = ip.strip_edges().split(".")
	if parts.size() == 4:
		var b0: int = clampi(int(parts[0]), 0, 255)
		var b1: int = clampi(int(parts[1]), 0, 255)
		var b2: int = clampi(int(parts[2]), 0, 255)
		var b3: int = clampi(int(parts[3]), 0, 255)
		var p: int = clampi(port, 1024, 65535)
		if p == NetworkManager.DEFAULT_PORT:
			return "ST-%02X%02X-%02X%02X" % [b0, b1, b2, b3]
		return "ST-%02X%02X-%02X%02X-%04X" % [b0, b1, b2, b3, p]
	return "%s:%d" % [ip.strip_edges(), clampi(port, 1024, 65535)]


static func _is_hex_string(s: String) -> bool:
	if s.is_empty():
		return false
	for i: int in range(s.length()):
		var c: int = s.unicode_at(i)
		var is_digit: bool = (c >= 48 and c <= 57)
		var is_hex_upper: bool = (c >= 65 and c <= 70)
		if not is_digit and not is_hex_upper:
			return false
	return true


static func _is_online_token6(tok: String) -> bool:
	if tok.length() != 6:
		return false
	if MqttWsClient.broker_index_for_code(tok.substr(0, 1)) < 0:
		return false
	for i: int in range(tok.length()):
		if OnlineRoomPeer.CODE_ALPHABET.find(tok.substr(i, 1)) == -1:
			return false
	return true


static func decode_room_code(raw: String) -> Dictionary:
	var cleaned: String = raw.strip_edges().replace("\"", "").replace("'", "")
	if cleaned.is_empty():
		return {"mode": "direct", "room_code": "", "room_token": "", "ip": "", "port": NetworkManager.DEFAULT_PORT, "valid": false, "error": "Inserisci il codice stanza o l'IP dell'amico."}

	# Extract ST-... token even if pasted inside a chat message (e.g. "Codice: ST-HK7M4P")
	var upper: String = cleaned.to_upper()
	var st_idx: int = upper.find("ST-")
	if st_idx >= 0:
		var token: String = upper.substr(st_idx).strip_edges()
		for sep: String in [" ", "\n", "\r", "\t", ",", ";"]:
			var sep_idx: int = token.find(sep)
			if sep_idx > 0:
				token = token.substr(0, sep_idx)
		var segs: PackedStringArray = token.split("-")

		# Cloud Online format: ST-XXXXXX (6 chars, first char selects broker H/E/M)
		if segs.size() == 2 and _is_online_token6(segs[1]):
			return {
				"mode": "online",
				"room_code": "ST-" + segs[1],
				"room_token": segs[1],
				"ip": "",
				"port": NetworkManager.DEFAULT_PORT,
				"valid": true,
				"error": "",
			}

		var hex_ip: String = ""
		var port_val: int = NetworkManager.DEFAULT_PORT

		# Legacy short format: ST-AABB-CCDD or ST-AABB-CCDD-PPPP
		if segs.size() >= 3 and segs[1].length() == 4 and segs[2].length() == 4:
			hex_ip = segs[1] + segs[2]
			if segs.size() >= 4 and not segs[3].is_empty():
				if segs[3].length() != 4 or not _is_hex_string(segs[3]):
					return {"mode": "direct", "room_code": "", "room_token": "", "ip": "", "port": NetworkManager.DEFAULT_PORT, "valid": false, "error": "Porta nel codice stanza non valida."}
				port_val = clampi(("0x" + segs[3]).hex_to_int(), 1024, 65535)
		# Legacy format: ST-AABBCCDD-PPPP or ST-AABBCCDD
		elif segs.size() >= 2 and segs[1].length() == 8:
			hex_ip = segs[1]
			if segs.size() >= 3 and not segs[2].is_empty():
				if segs[2].length() != 4 or not _is_hex_string(segs[2]):
					return {"mode": "direct", "room_code": "", "room_token": "", "ip": "", "port": NetworkManager.DEFAULT_PORT, "valid": false, "error": "Porta nel codice stanza non valida."}
				port_val = clampi(("0x" + segs[2]).hex_to_int(), 1024, 65535)

		if hex_ip.length() == 8 and _is_hex_string(hex_ip):
			var b0: int = ("0x" + hex_ip.substr(0, 2)).hex_to_int()
			var b1: int = ("0x" + hex_ip.substr(2, 2)).hex_to_int()
			var b2: int = ("0x" + hex_ip.substr(4, 2)).hex_to_int()
			var b3: int = ("0x" + hex_ip.substr(6, 2)).hex_to_int()
			return {"mode": "direct", "room_code": "", "room_token": "", "ip": "%d.%d.%d.%d" % [b0, b1, b2, b3], "port": port_val, "valid": true, "error": ""}
		return {"mode": "direct", "room_code": "", "room_token": "", "ip": "", "port": NetworkManager.DEFAULT_PORT, "valid": false, "error": "Codice stanza non valido. Esempio: ST-HK7M4P"}

	# Bare 6-char online token without ST- prefix
	if upper.find(".") == -1 and upper.find(":") == -1 and _is_online_token6(upper):
		return {
			"mode": "online",
			"room_code": "ST-" + upper,
			"room_token": upper,
			"ip": "",
			"port": NetworkManager.DEFAULT_PORT,
			"valid": true,
			"error": "",
		}

	# Direct IP:PORT or IP / hostname
	var colon_parts: PackedStringArray = cleaned.split(":")
	if colon_parts.size() == 2 and not colon_parts[0].is_empty() and colon_parts[1].is_valid_int():
		return {
			"mode": "direct",
			"room_code": "",
			"room_token": "",
			"ip": colon_parts[0].strip_edges(),
			"port": clampi(int(colon_parts[1]), 1024, 65535),
			"valid": true,
			"error": "",
		}
	if cleaned.find(" ") == -1:
		return {"mode": "direct", "room_code": "", "room_token": "", "ip": cleaned, "port": NetworkManager.DEFAULT_PORT, "valid": true, "error": ""}
	return {"mode": "direct", "room_code": "", "room_token": "", "ip": "", "port": NetworkManager.DEFAULT_PORT, "valid": false, "error": "Formato non riconosciuto. Incolla il codice ST-XXXXXX oppure un IP."}
