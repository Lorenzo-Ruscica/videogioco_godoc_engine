class_name OnlineRoomPeer
extends MultiplayerPeerExtension

signal room_ready(room_code: String)
signal transport_status_changed(status_text: String, direct_udp_count: int)

const MAGIC_BYTE: int = 0x53 # 'S'
const PKT_CTRL: int = 0x00
const PKT_UDP_PROBE: int = 0x01
const PKT_UDP_PROBE_ACK: int = 0x02
const PKT_UDP_KEEPALIVE: int = 0x03
const PKT_DATA: int = 0x10

const CODE_ALPHABET: String = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
const TOPIC_PREFIX: String = "sottotensione/r2"
const MAX_UDP_PAYLOAD: int = 1350
const UDP_PROBE_INTERVAL_SEC: float = 0.45
const UDP_KEEPALIVE_INTERVAL_SEC: float = 1.25
const UDP_STALE_TIMEOUT_SEC: float = 4.0
const JOIN_REQ_INTERVAL_SEC: float = 0.75
const STUN_QUERY_INTERVAL_SEC: float = 0.65

var room_code: String = ""
var room_token: String = ""
var is_relay_connected: bool = false
var failure_reason: String = ""
var local_lan_ips: Array[String] = []

var _is_srv: bool = false
var _unique_id: int = 0
var _max_clients: int = 3
var _conn_status: MultiplayerPeer.ConnectionStatus = MultiplayerPeer.CONNECTION_DISCONNECTED
var _refuse_new: bool = false

var _target_peer: int = 0
var _out_mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _out_chan: int = 0
var _cur_pkt_peer: int = 1
var _cur_pkt_mode: MultiplayerPeer.TransferMode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
var _cur_pkt_chan: int = 0

var _mqtt: MqttWsClient = null
var _broker_idx: int = 0
var _room_suffix: String = ""
var _local_udp_token: int = 0

var _udp: PacketPeerUDP = null
var _local_udp_port: int = 0
var _stun_ext_ip: String = ""
var _stun_ext_port: int = 0
var _stun_targets: Array[Dictionary] = []
var _stun_resolve_thread: Thread = null
var _stun_query_timer: float = 0.0
var _stun_queries_sent: int = 0

var _peers: Dictionary = {} # peer_id -> Dictionary state
var _active_peers: Dictionary = {} # peer_id -> true (after peer_connected emitted)
var _pending_events: Array[Dictionary] = [] # [{type, id}]
var _raw_data_queue: Array[Dictionary] = [] # buffered until sender active
var _inbox: Array[Dictionary] = [] # [{from, mode, chan, data}]

var _tx_seq_by_key: Dictionary = {}
var _rx_seq_by_key: Dictionary = {}
var _join_req_timer: float = 0.0
var _udp_probe_timer: float = 0.0
var _udp_keepalive_timer: float = 0.0
var _last_poll_ms: int = 0
var _last_status_report: String = ""


func create_host(max_clients: int = 3, preferred_lan_ips: Array[String] = []) -> Error:
	_reset_all()
	_is_srv = true
	_unique_id = 1
	_max_clients = clampi(max_clients, 1, 7)
	local_lan_ips = preferred_lan_ips.duplicate()
	_conn_status = MultiplayerPeer.CONNECTION_CONNECTED
	_local_udp_token = randi() & 0x7FFFFFFF
	if _local_udp_token == 0:
		_local_udp_token = 1337

	_room_suffix = _generate_suffix(5)
	_broker_idx = 0
	_update_room_code_from_broker()
	_init_udp_and_stun()

	_mqtt = MqttWsClient.new()
	_mqtt.connected.connect(_on_mqtt_connected)
	_mqtt.disconnected.connect(_on_mqtt_disconnected)
	_mqtt.message_received.connect(_on_mqtt_message)
	var sub_c2h: String = "%s/%s/c2h" % [TOPIC_PREFIX, room_token]
	var err: Error = _mqtt.connect_to_broker(_broker_idx, [sub_c2h])
	if err != OK:
		_try_next_host_broker()
	_emit_transport_status("CONNESSIONE CLOUD...")
	return OK


func create_client(token6: String, preferred_lan_ips: Array[String] = []) -> Error:
	_reset_all()
	var clean: String = token6.strip_edges().to_upper()
	if clean.length() != 6:
		failure_reason = "Codice stanza online non valido."
		return ERR_INVALID_PARAMETER
	var b_idx: int = MqttWsClient.broker_index_for_code(clean.substr(0, 1))
	if b_idx < 0:
		failure_reason = "Prefisso broker non riconosciuto."
		return ERR_INVALID_PARAMETER

	_is_srv = false
	_unique_id = randi_range(2, 0x3FFFFFFF)
	_broker_idx = b_idx
	room_token = clean
	room_code = "ST-" + clean
	_room_suffix = clean.substr(1)
	local_lan_ips = preferred_lan_ips.duplicate()
	_conn_status = MultiplayerPeer.CONNECTION_CONNECTING
	_local_udp_token = randi() & 0x7FFFFFFF
	if _local_udp_token == 0:
		_local_udp_token = 2468

	_init_udp_and_stun()

	_mqtt = MqttWsClient.new()
	_mqtt.connected.connect(_on_mqtt_connected)
	_mqtt.disconnected.connect(_on_mqtt_disconnected)
	_mqtt.message_received.connect(_on_mqtt_message)
	var sub_direct: String = "%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, _unique_id]
	var sub_all: String = "%s/%s/h2c/all" % [TOPIC_PREFIX, room_token]
	var err: Error = _mqtt.connect_to_broker(_broker_idx, [sub_direct, sub_all])
	if err != OK:
		failure_reason = "Impossibile connettersi al server Cloud."
		_conn_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		return err
	_emit_transport_status("CONNESSIONE CLOUD...")
	return OK


func get_direct_udp_peer_count() -> int:
	var count: int = 0
	for pid: Variant in _peers.keys():
		if bool((_peers[pid] as Dictionary).get("direct_udp", false)):
			count += 1
	return count


func _generate_suffix(length: int) -> String:
	var out: String = ""
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	for _i: int in range(length):
		out += CODE_ALPHABET[rng.randi_range(0, CODE_ALPHABET.length() - 1)]
	return out


func _update_room_code_from_broker() -> void:
	room_token = MqttWsClient.broker_code_at(_broker_idx) + _room_suffix
	room_code = "ST-" + room_token


func _try_next_host_broker() -> void:
	if not _is_srv or _conn_status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	if _broker_idx + 1 < MqttWsClient.BROKERS.size():
		_broker_idx += 1
		_update_room_code_from_broker()
		var sub_c2h: String = "%s/%s/c2h" % [TOPIC_PREFIX, room_token]
		_mqtt.connect_to_broker(_broker_idx, [sub_c2h])
		_emit_transport_status("CAMBIO SERVER CLOUD...")
	else:
		failure_reason = "Nessun server Cloud raggiungibile."
		_emit_transport_status("CLOUD NON RAGGIUNGIBILE")


func _init_udp_and_stun() -> void:
	_udp = PacketPeerUDP.new()
	if _udp.bind(0, "0.0.0.0") != OK:
		_udp = null
		_local_udp_port = 0
		return
	_local_udp_port = _udp.get_local_port()
	_stun_queries_sent = 0
	_stun_query_timer = 0.05
	_stun_targets = [
		{"ip": "74.125.250.129", "port": 19302},
		{"ip": "162.159.207.0", "port": 3478},
	]
	_stun_resolve_thread = Thread.new()
	if _stun_resolve_thread.start(_resolve_stun_hosts_worker) != OK:
		_stun_resolve_thread = null


func _resolve_stun_hosts_worker() -> void:
	var resolved: Array[Dictionary] = []
	for item: Dictionary in [
		{"host": "stun.l.google.com", "port": 19302},
		{"host": "stun.cloudflare.com", "port": 3478},
	]:
		var ip_res: String = IP.resolve_hostname(String(item["host"]), IP.TYPE_IPV4)
		if not ip_res.is_empty() and ip_res.find(".") != -1:
			resolved.append({"ip": ip_res, "port": int(item["port"])})
	call_deferred("_on_stun_hosts_resolved", resolved)


func _on_stun_hosts_resolved(resolved: Array[Dictionary]) -> void:
	if _stun_resolve_thread != null and _stun_resolve_thread.is_started():
		_stun_resolve_thread.wait_to_finish()
	_stun_resolve_thread = null
	if not resolved.is_empty():
		_stun_targets = resolved


func _on_mqtt_connected() -> void:
	is_relay_connected = true
	if _is_srv:
		room_ready.emit(room_code)
		_emit_transport_status("CLOUD PRONTO")
	else:
		_join_req_timer = 0.0
		_send_join_request()
		_emit_transport_status("INGRESSO STANZA...")


func _on_mqtt_disconnected() -> void:
	is_relay_connected = false
	if _conn_status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	if _is_srv:
		if not room_ready_has_fired():
			_try_next_host_broker()
		else:
			# Auto-reconnect seamlessly on the same broker/room_token
			var sub_c2h: String = "%s/%s/c2h" % [TOPIC_PREFIX, room_token]
			_mqtt.connect_to_broker(_broker_idx, [sub_c2h])
			_emit_transport_status("RICONNESSIONE CLOUD...")
	else:
		if _conn_status == MultiplayerPeer.CONNECTION_CONNECTING:
			failure_reason = "Server Cloud non raggiungibile."
			_conn_status = MultiplayerPeer.CONNECTION_DISCONNECTED
		elif _conn_status == MultiplayerPeer.CONNECTION_CONNECTED:
			var sub_direct: String = "%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, _unique_id]
			var sub_all: String = "%s/%s/h2c/all" % [TOPIC_PREFIX, room_token]
			_mqtt.connect_to_broker(_broker_idx, [sub_direct, sub_all])
			_emit_transport_status("RICONNESSIONE CLOUD...")


func room_ready_has_fired() -> bool:
	return not room_code.is_empty() and _mqtt != null and _mqtt.is_mqtt_connected


func _build_local_candidates() -> Array:
	var eps: Array = []
	if not _stun_ext_ip.is_empty() and _stun_ext_port > 0:
		eps.append([_stun_ext_ip, _stun_ext_port])
	if _local_udp_port > 0:
		for lip: String in local_lan_ips:
			if not lip.is_empty():
				eps.append([lip, _local_udp_port])
	return eps


func _send_join_request() -> void:
	if _is_srv or _mqtt == null or not _mqtt.is_mqtt_connected:
		return
	var msg := {
		"t": "JOIN_REQ",
		"pid": _unique_id,
		"tok": _local_udp_token,
		"eps": _build_local_candidates(),
	}
	var payload: PackedByteArray = _encode_ctrl(msg)
	_mqtt.publish_raw("%s/%s/c2h" % [TOPIC_PREFIX, room_token], payload)


func _send_candidate_update(target_pid: int) -> void:
	if _mqtt == null or not _mqtt.is_mqtt_connected:
		return
	var eps: Array = _build_local_candidates()
	if eps.is_empty():
		return
	var msg := {
		"t": "CAND",
		"pid": _unique_id,
		"tok": _local_udp_token,
		"eps": eps,
	}
	var payload: PackedByteArray = _encode_ctrl(msg)
	if _is_srv:
		_mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, target_pid], payload)
	else:
		_mqtt.publish_raw("%s/%s/c2h" % [TOPIC_PREFIX, room_token], payload)


func _on_mqtt_message(_topic: String, payload: PackedByteArray) -> void:
	if payload.size() < 2 or payload[0] != MAGIC_BYTE:
		return
	var kind: int = payload[1]
	if kind == PKT_CTRL:
		var json_str: String = payload.slice(2).get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(json_str)
		if parsed is Dictionary:
			_handle_ctrl_message(parsed as Dictionary)
	elif kind == PKT_DATA:
		_handle_data_frame(payload)


func _handle_ctrl_message(msg: Dictionary) -> void:
	var msg_type: String = String(msg.get("t", ""))
	var sender_pid: int = int(msg.get("pid", 0))
	if sender_pid == 0 or sender_pid == _unique_id:
		return

	if _is_srv:
		match msg_type:
			"JOIN_REQ":
				if _refuse_new or (not _peers.has(sender_pid) and _peers.size() >= _max_clients):
					var rej := _encode_ctrl({"t": "JOIN_REJECT", "pid": 1, "reason": "La stanza è piena o chiusa."})
					_mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, sender_pid], rej)
					return
				var is_new: bool = not _peers.has(sender_pid)
				_register_or_update_peer(sender_pid, int(msg.get("tok", 0)), msg.get("eps", []) as Array)
				var ack := _encode_ctrl({
					"t": "JOIN_ACK",
					"pid": 1,
					"tok": _local_udp_token,
					"eps": _build_local_candidates(),
				})
				_mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, sender_pid], ack)
				if is_new:
					_pending_events.append({"type": "connect", "id": sender_pid})
			"CAND":
				if _peers.has(sender_pid):
					_register_or_update_peer(sender_pid, int(msg.get("tok", 0)), msg.get("eps", []) as Array)
			"BYE":
				if _peers.has(sender_pid):
					_peers.erase(sender_pid)
					_pending_events.append({"type": "disconnect", "id": sender_pid})
					_refresh_status_label()
	else:
		match msg_type:
			"JOIN_ACK":
				if sender_pid != 1:
					return
				var was_connecting: bool = (_conn_status == MultiplayerPeer.CONNECTION_CONNECTING)
				_register_or_update_peer(1, int(msg.get("tok", 0)), msg.get("eps", []) as Array)
				if was_connecting:
					_conn_status = MultiplayerPeer.CONNECTION_CONNECTED
					_pending_events.append({"type": "connect", "id": 1})
					_emit_transport_status("CONNESSO (CLOUD)")
			"JOIN_REJECT":
				failure_reason = String(msg.get("reason", "Connessione rifiutata dall'Host."))
				_conn_status = MultiplayerPeer.CONNECTION_DISCONNECTED
			"CAND":
				if _peers.has(sender_pid):
					_register_or_update_peer(sender_pid, int(msg.get("tok", 0)), msg.get("eps", []) as Array)
			"BYE":
				if sender_pid == 1:
					_peers.erase(1)
					_pending_events.append({"type": "disconnect", "id": 1})
					_conn_status = MultiplayerPeer.CONNECTION_DISCONNECTED


func _register_or_update_peer(pid: int, tok: int, raw_eps: Array) -> void:
	var clean_eps: Array = []
	for item: Variant in raw_eps:
		if item is Array and (item as Array).size() >= 2:
			var ep := item as Array
			var ip_s: String = String(ep[0]).strip_edges()
			var p_val: int = int(ep[1])
			if not ip_s.is_empty() and p_val > 0 and p_val <= 65535:
				clean_eps.append([ip_s, p_val])
	if _peers.has(pid):
		var st: Dictionary = _peers[pid]
		if tok != 0:
			st["token"] = tok
		if not clean_eps.is_empty():
			st["eps"] = clean_eps
	else:
		_peers[pid] = {
			"token": tok,
			"eps": clean_eps,
			"direct_udp": false,
			"udp_ip": "",
			"udp_port": 0,
			"last_udp_rx_ms": 0,
		}


func _handle_data_frame(frame: PackedByteArray) -> void:
	if frame.size() < 12:
		return
	var sender_id: int = frame.decode_s32(2)
	if sender_id == _unique_id or sender_id <= 0:
		return
	if not _peers.has(sender_id):
		return
	var mode_val: int = frame[6]
	var chan_val: int = frame[7]
	var seq_val: int = frame.decode_u32(8)
	var payload: PackedByteArray = frame.slice(12)

	if mode_val == MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED:
		var seq_key: String = "%d:%d" % [sender_id, chan_val]
		var prev_seq: int = int(_rx_seq_by_key.get(seq_key, -1))
		if seq_val <= prev_seq:
			return
		_rx_seq_by_key[seq_key] = seq_val

	_raw_data_queue.append({
		"from": sender_id,
		"mode": mode_val,
		"chan": chan_val,
		"data": payload,
	})


func _poll_udp(dt: float) -> void:
	if _udp == null:
		return

	# STUN discovery
	if _stun_ext_ip.is_empty() and _stun_queries_sent < 6 and not _stun_targets.is_empty():
		_stun_query_timer -= dt
		if _stun_query_timer <= 0.0:
			_stun_query_timer = STUN_QUERY_INTERVAL_SEC
			var tgt: Dictionary = _stun_targets[_stun_queries_sent % _stun_targets.size()]
			_stun_queries_sent += 1
			_send_stun_binding_request(String(tgt["ip"]), int(tgt["port"]))

	# Read incoming UDP packets
	var now_ms: int = Time.get_ticks_msec()
	while _udp.get_available_packet_count() > 0:
		var pkt: PackedByteArray = _udp.get_packet()
		var src_ip: String = _udp.get_packet_ip()
		var src_port: int = _udp.get_packet_port()
		if pkt.size() >= 20 and pkt[0] == 0x01 and pkt[1] == 0x01 and pkt.decode_u32(4) == 0x2112A442:
			_parse_stun_binding_response(pkt)
			continue
		if pkt.size() < 2 or pkt[0] != MAGIC_BYTE:
			continue
		var kind: int = pkt[1]
		if kind == PKT_UDP_PROBE and pkt.size() >= 10:
			var pid: int = pkt.decode_s32(2)
			var tok: int = pkt.decode_u32(6)
			if _peers.has(pid):
				var pst: Dictionary = _peers[pid]
				if int(pst.get("token", 0)) == tok:
					var was_direct: bool = bool(pst.get("direct_udp", false))
					pst["direct_udp"] = true
					pst["udp_ip"] = src_ip
					pst["udp_port"] = src_port
					pst["last_udp_rx_ms"] = now_ms
					_send_udp_packet(src_ip, src_port, _build_udp_ctrl_packet(PKT_UDP_PROBE_ACK, _unique_id, _local_udp_token))
					if not was_direct:
						_refresh_status_label()
		elif kind == PKT_UDP_PROBE_ACK and pkt.size() >= 10:
			var pid2: int = pkt.decode_s32(2)
			var tok2: int = pkt.decode_u32(6)
			if _peers.has(pid2):
				var pst2: Dictionary = _peers[pid2]
				if int(pst2.get("token", 0)) == tok2:
					var was_direct2: bool = bool(pst2.get("direct_udp", false))
					pst2["direct_udp"] = true
					pst2["udp_ip"] = src_ip
					pst2["udp_port"] = src_port
					pst2["last_udp_rx_ms"] = now_ms
					if not was_direct2:
						_refresh_status_label()
		elif kind == PKT_UDP_KEEPALIVE and pkt.size() >= 6:
			var pid3: int = pkt.decode_s32(2)
			if _peers.has(pid3):
				(_peers[pid3] as Dictionary)["last_udp_rx_ms"] = now_ms
		elif kind == PKT_DATA and pkt.size() >= 12:
			var pid4: int = pkt.decode_s32(2)
			if _peers.has(pid4):
				(_peers[pid4] as Dictionary)["last_udp_rx_ms"] = now_ms
			_handle_data_frame(pkt)

	# Send hole-punch probes to peers not yet direct over UDP
	_udp_probe_timer -= dt
	if _udp_probe_timer <= 0.0:
		_udp_probe_timer = UDP_PROBE_INTERVAL_SEC
		var probe_pkt: PackedByteArray = _build_udp_ctrl_packet(PKT_UDP_PROBE, _unique_id, _local_udp_token)
		for pid_v: Variant in _peers.keys():
			var pst: Dictionary = _peers[pid_v]
			if bool(pst.get("direct_udp", false)):
				continue
			for ep_v: Variant in pst.get("eps", []):
				var ep := ep_v as Array
				_send_udp_packet(String(ep[0]), int(ep[1]), probe_pkt)

	# Keepalive & stale detection for active UDP peers
	_udp_keepalive_timer -= dt
	if _udp_keepalive_timer <= 0.0:
		_udp_keepalive_timer = UDP_KEEPALIVE_INTERVAL_SEC
		var ka_pkt: PackedByteArray = _build_udp_ctrl_packet(PKT_UDP_KEEPALIVE, _unique_id, _local_udp_token)
		var changed_stale: bool = false
		for pid_v: Variant in _peers.keys():
			var pst: Dictionary = _peers[pid_v]
			if not bool(pst.get("direct_udp", false)):
				continue
			var last_rx: int = int(pst.get("last_udp_rx_ms", 0))
			if float(now_ms - last_rx) * 0.001 > UDP_STALE_TIMEOUT_SEC:
				pst["direct_udp"] = false
				changed_stale = true
			else:
				_send_udp_packet(String(pst.get("udp_ip", "")), int(pst.get("udp_port", 0)), ka_pkt)
		if changed_stale:
			_refresh_status_label()


func _send_stun_binding_request(ip_s: String, port: int) -> void:
	if _udp == null or ip_s.is_empty():
		return
	var pkt := PackedByteArray()
	pkt.resize(20)
	pkt.encode_u16(0, 0x0001) # Binding Request (big-endian manual below)
	pkt[0] = 0x00; pkt[1] = 0x01
	pkt[2] = 0x00; pkt[3] = 0x00
	pkt[4] = 0x21; pkt[5] = 0x12; pkt[6] = 0xA4; pkt[7] = 0x42
	for i: int in range(8, 20):
		pkt[i] = randi() & 0xFF
	_send_udp_packet(ip_s, port, pkt)


func _parse_stun_binding_response(pkt: PackedByteArray) -> void:
	var pos: int = 20
	var mapped_ip: String = ""
	var mapped_port: int = 0
	while pos + 4 <= pkt.size():
		var atype: int = (pkt[pos] << 8) | pkt[pos + 1]
		var alen: int = (pkt[pos + 2] << 8) | pkt[pos + 3]
		var val_start: int = pos + 4
		if val_start + alen > pkt.size():
			break
		if atype == 0x0020 and alen >= 8 and pkt[val_start + 1] == 0x01:
			var xport: int = ((pkt[val_start + 2] << 8) | pkt[val_start + 3]) ^ 0x2112
			var b0: int = pkt[val_start + 4] ^ 0x21
			var b1: int = pkt[val_start + 5] ^ 0x12
			var b2: int = pkt[val_start + 6] ^ 0xA4
			var b3: int = pkt[val_start + 7] ^ 0x42
			mapped_ip = "%d.%d.%d.%d" % [b0, b1, b2, b3]
			mapped_port = xport
			break
		elif atype == 0x0001 and alen >= 8 and pkt[val_start + 1] == 0x01:
			mapped_port = (pkt[val_start + 2] << 8) | pkt[val_start + 3]
			mapped_ip = "%d.%d.%d.%d" % [pkt[val_start + 4], pkt[val_start + 5], pkt[val_start + 6], pkt[val_start + 7]]
		pos += 4 + ((alen + 3) & ~3)

	if not mapped_ip.is_empty() and mapped_port > 0 and (mapped_ip != _stun_ext_ip or mapped_port != _stun_ext_port):
		_stun_ext_ip = mapped_ip
		_stun_ext_port = mapped_port
		if _is_srv:
			for pid_v: Variant in _peers.keys():
				_send_candidate_update(int(pid_v))
		elif _conn_status == MultiplayerPeer.CONNECTION_CONNECTED:
			_send_candidate_update(1)


func _send_udp_packet(ip_s: String, port: int, data: PackedByteArray) -> void:
	if _udp == null or ip_s.is_empty() or port <= 0:
		return
	if _udp.set_dest_address(ip_s, port) == OK:
		_udp.put_packet(data)


static func _build_udp_ctrl_packet(kind: int, pid: int, tok: int) -> PackedByteArray:
	var pkt := PackedByteArray()
	pkt.resize(10)
	pkt[0] = MAGIC_BYTE
	pkt[1] = kind
	pkt.encode_s32(2, pid)
	pkt.encode_u32(6, tok)
	return pkt


static func _encode_ctrl(dict: Dictionary) -> PackedByteArray:
	var out := PackedByteArray([MAGIC_BYTE, PKT_CTRL])
	out.append_array(JSON.stringify(dict).to_utf8_buffer())
	return out


func _build_data_frame(mode_val: int, chan_val: int, seq_val: int, p_buffer: PackedByteArray) -> PackedByteArray:
	var frame := PackedByteArray()
	frame.resize(12)
	frame[0] = MAGIC_BYTE
	frame[1] = PKT_DATA
	frame.encode_s32(2, _unique_id)
	frame[6] = mode_val & 0xFF
	frame[7] = chan_val & 0xFF
	frame.encode_u32(8, seq_val)
	frame.append_array(p_buffer)
	return frame


func _refresh_status_label() -> void:
	var d_cnt: int = get_direct_udp_peer_count()
	var txt: String = "CLOUD PRONTO"
	if not is_relay_connected:
		txt = "RICONNESSIONE CLOUD..."
	elif d_cnt > 0:
		txt = "P2P DIRETTO ✓"
	elif not _peers.is_empty():
		txt = "CLOUD RELAY ✓"
	_emit_transport_status(txt)


func _emit_transport_status(txt: String) -> void:
	var d_cnt: int = get_direct_udp_peer_count()
	if txt != _last_status_report:
		_last_status_report = txt
		transport_status_changed.emit(txt, d_cnt)


func _reset_all() -> void:
	if _stun_resolve_thread != null and _stun_resolve_thread.is_started():
		_stun_resolve_thread.wait_to_finish()
	_stun_resolve_thread = null
	if _mqtt != null:
		_mqtt.close()
		_mqtt = null
	if _udp != null:
		_udp.close()
		_udp = null
	is_relay_connected = false
	failure_reason = ""
	_peers.clear()
	_active_peers.clear()
	_pending_events.clear()
	_raw_data_queue.clear()
	_inbox.clear()
	_tx_seq_by_key.clear()
	_rx_seq_by_key.clear()
	_stun_ext_ip = ""
	_stun_ext_port = 0
	_local_udp_port = 0
	_last_poll_ms = Time.get_ticks_msec()
	_last_status_report = ""


# ============================================================
# MultiplayerPeerExtension Virtual Contract
# ============================================================

func _poll() -> void:
	if _conn_status == MultiplayerPeer.CONNECTION_DISCONNECTED:
		return
	var now_ms: int = Time.get_ticks_msec()
	var dt: float = clampf(float(now_ms - _last_poll_ms) * 0.001, 0.0, 0.25)
	_last_poll_ms = now_ms

	if _mqtt != null:
		_mqtt.poll()
	_poll_udp(dt)

	if not _is_srv and _conn_status == MultiplayerPeer.CONNECTION_CONNECTING and is_relay_connected:
		_join_req_timer -= dt
		if _join_req_timer <= 0.0:
			_join_req_timer = JOIN_REQ_INTERVAL_SEC
			_send_join_request()

	# Emit peer_connected / peer_disconnected BEFORE moving data packets to _inbox
	while not _pending_events.is_empty():
		var ev: Dictionary = _pending_events.pop_front()
		var pid: int = int(ev["id"])
		if String(ev["type"]) == "connect":
			_active_peers[pid] = true
			peer_connected.emit(pid)
		else:
			_active_peers.erase(pid)
			peer_disconnected.emit(pid)

	if not _raw_data_queue.is_empty():
		var still_waiting: Array[Dictionary] = []
		for pkt: Dictionary in _raw_data_queue:
			var from_pid: int = int(pkt["from"])
			if _active_peers.has(from_pid):
				_inbox.append(pkt)
			elif _peers.has(from_pid):
				still_waiting.append(pkt)
		_raw_data_queue = still_waiting


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _conn_status != MultiplayerPeer.CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if _mqtt == null:
		return ERR_UNCONFIGURED

	var seq_key: String = "%d:%d" % [_target_peer, _out_chan]
	var seq_val: int = int(_tx_seq_by_key.get(seq_key, 0)) + 1
	_tx_seq_by_key[seq_key] = seq_val
	var frame: PackedByteArray = _build_data_frame(int(_out_mode), _out_chan, seq_val, p_buffer)
	var allow_udp: bool = (_out_mode != MultiplayerPeer.TRANSFER_MODE_RELIABLE) and (p_buffer.size() <= MAX_UDP_PAYLOAD)

	if not _is_srv:
		var host_st: Dictionary = _peers.get(1, {})
		if allow_udp and bool(host_st.get("direct_udp", false)):
			_send_udp_packet(String(host_st.get("udp_ip", "")), int(host_st.get("udp_port", 0)), frame)
			return OK
		return _mqtt.publish_raw("%s/%s/c2h" % [TOPIC_PREFIX, room_token], frame)

	# Host routing
	if _target_peer > 0:
		if not _peers.has(_target_peer):
			return ERR_DOES_NOT_EXIST
		var pst: Dictionary = _peers[_target_peer]
		if allow_udp and bool(pst.get("direct_udp", false)):
			_send_udp_packet(String(pst.get("udp_ip", "")), int(pst.get("udp_port", 0)), frame)
			return OK
		return _mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, _target_peer], frame)

	var exclude_pid: int = -_target_peer if _target_peer < 0 else 0
	var relay_targets: Array[int] = []
	for pid_v: Variant in _peers.keys():
		var pid: int = int(pid_v)
		if pid == exclude_pid:
			continue
		var pst: Dictionary = _peers[pid]
		if allow_udp and bool(pst.get("direct_udp", false)):
			_send_udp_packet(String(pst.get("udp_ip", "")), int(pst.get("udp_port", 0)), frame)
		else:
			relay_targets.append(pid)

	if relay_targets.is_empty():
		return OK
	if exclude_pid == 0 and relay_targets.size() == _peers.size():
		return _mqtt.publish_raw("%s/%s/h2c/all" % [TOPIC_PREFIX, room_token], frame)
	for r_pid: int in relay_targets:
		_mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, r_pid], frame)
	return OK


func _get_packet_script() -> PackedByteArray:
	if _inbox.is_empty():
		return PackedByteArray()
	var pkt: Dictionary = _inbox.pop_front()
	_cur_pkt_peer = int(pkt["from"])
	_cur_pkt_mode = int(pkt["mode"]) as MultiplayerPeer.TransferMode
	_cur_pkt_chan = int(pkt["chan"])
	return pkt["data"] as PackedByteArray


func _get_available_packet_count() -> int:
	return _inbox.size()


func _get_max_packet_size() -> int:
	return 1048576


func _get_packet_channel() -> int:
	if not _inbox.is_empty():
		return int((_inbox[0] as Dictionary)["chan"])
	return _cur_pkt_chan


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	if not _inbox.is_empty():
		return int((_inbox[0] as Dictionary)["mode"]) as MultiplayerPeer.TransferMode
	return _cur_pkt_mode


func _get_transfer_channel() -> int:
	return _out_chan


func _set_transfer_channel(p_channel: int) -> void:
	_out_chan = p_channel


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _out_mode


func _set_transfer_mode(p_mode: MultiplayerPeer.TransferMode) -> void:
	_out_mode = p_mode


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer


func _get_packet_peer() -> int:
	if not _inbox.is_empty():
		return int((_inbox[0] as Dictionary)["from"])
	return _cur_pkt_peer


func _is_server() -> bool:
	return _is_srv


func _get_unique_id() -> int:
	return _unique_id


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refuse_new = p_enable


func _is_refusing_new_connections() -> bool:
	return _refuse_new


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _conn_status


func _disconnect_peer(p_peer: int, _p_force: bool) -> void:
	if _peers.has(p_peer):
		if _mqtt != null and _mqtt.is_mqtt_connected and _is_srv:
			_mqtt.publish_raw("%s/%s/h2c/%d" % [TOPIC_PREFIX, room_token, p_peer], _encode_ctrl({"t": "BYE", "pid": 1}))
		_peers.erase(p_peer)
		_pending_events.append({"type": "disconnect", "id": p_peer})


func _close() -> void:
	if _mqtt != null and _mqtt.is_mqtt_connected and not room_token.is_empty():
		var bye: PackedByteArray = _encode_ctrl({"t": "BYE", "pid": _unique_id})
		if _is_srv:
			_mqtt.publish_raw("%s/%s/h2c/all" % [TOPIC_PREFIX, room_token], bye)
		else:
			_mqtt.publish_raw("%s/%s/c2h" % [TOPIC_PREFIX, room_token], bye)
	_conn_status = MultiplayerPeer.CONNECTION_DISCONNECTED
	_reset_all()
