class_name MqttWsClient
extends RefCounted

signal connected()
signal disconnected()
signal message_received(topic: String, payload: PackedByteArray)

const BROKERS: Array[Dictionary] = [
	{"code": "H", "url": "wss://broker.hivemq.com:8884/mqtt"},
	{"code": "E", "url": "wss://broker.emqx.io:8084/mqtt"},
	{"code": "M", "url": "wss://test.mosquitto.org:8081/mqtt"},
]

const CONNECT_TIMEOUT_SEC: float = 3.2
const KEEPALIVE_SEC: int = 25
const PING_INTERVAL_SEC: float = 16.0

var broker_index: int = 0
var is_mqtt_connected: bool = false
var client_id: String = ""

var _ws: WebSocketPeer = null
var _rx_buf := PackedByteArray()
var _subscriptions: Array[String] = []
var _connect_sent: bool = false
var _next_packet_id: int = 1
var _connect_elapsed: float = 0.0
var _ping_timer: float = 0.0
var _last_poll_msec: int = 0
var _closed_explicitly: bool = false


static func broker_index_for_code(code_char: String) -> int:
	var up: String = code_char.strip_edges().to_upper()
	for i: int in range(BROKERS.size()):
		if String(BROKERS[i]["code"]) == up:
			return i
	return -1


static func broker_code_at(idx: int) -> String:
	if idx >= 0 and idx < BROKERS.size():
		return String(BROKERS[idx]["code"])
	return "H"


func connect_to_broker(idx: int, sub_topics: Array[String] = []) -> Error:
	close()
	_closed_explicitly = false
	broker_index = clampi(idx, 0, BROKERS.size() - 1)
	_subscriptions = sub_topics.duplicate()
	_rx_buf.clear()
	_connect_sent = false
	is_mqtt_connected = false
	_connect_elapsed = 0.0
	_ping_timer = 0.0
	_last_poll_msec = Time.get_ticks_msec()

	if client_id.is_empty():
		client_id = "st_%08x_%04x" % [randi(), randi() & 0xFFFF]

	_ws = WebSocketPeer.new()
	_ws.supported_protocols = PackedStringArray(["mqtt"])
	_ws.inbound_buffer_size = 2097152
	_ws.outbound_buffer_size = 2097152
	var url: String = String(BROKERS[broker_index]["url"])
	var err: Error = _ws.connect_to_url(url)
	if err != OK:
		_ws = null
		return err
	return OK


func add_subscription(topic: String) -> void:
	if not _subscriptions.has(topic):
		_subscriptions.append(topic)
	if is_mqtt_connected and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send_subscribe(topic)


func publish_raw(topic: String, payload: PackedByteArray) -> Error:
	if not is_mqtt_connected or _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNAVAILABLE
	var topic_bytes: PackedByteArray = topic.to_utf8_buffer()
	var body := PackedByteArray()
	_append_u16_be(body, topic_bytes.size())
	body.append_array(topic_bytes)
	body.append_array(payload)

	var pkt := PackedByteArray()
	pkt.append(0x30) # PUBLISH QoS 0
	_append_var_len(pkt, body.size())
	pkt.append_array(body)
	return _ws.put_packet(pkt)


func poll() -> void:
	if _ws == null:
		return
	var now_ms: int = Time.get_ticks_msec()
	var dt: float = clampf(float(now_ms - _last_poll_msec) * 0.001, 0.0, 0.25)
	_last_poll_msec = now_ms

	_ws.poll()
	var st: WebSocketPeer.State = _ws.get_ready_state()

	if st == WebSocketPeer.STATE_CONNECTING:
		_connect_elapsed += dt
		if _connect_elapsed >= CONNECT_TIMEOUT_SEC:
			_handle_drop()
		return

	if st == WebSocketPeer.STATE_OPEN:
		if not _connect_sent:
			_send_connect()
			_connect_sent = true
			_connect_elapsed = 0.0
		elif not is_mqtt_connected:
			_connect_elapsed += dt
			if _connect_elapsed >= CONNECT_TIMEOUT_SEC:
				_handle_drop()
				return

		while _ws != null and _ws.get_available_packet_count() > 0:
			var chunk: PackedByteArray = _ws.get_packet()
			if not chunk.is_empty():
				_rx_buf.append_array(chunk)
		_process_rx_buffer()

		if is_mqtt_connected and _ws != null:
			_ping_timer += dt
			if _ping_timer >= PING_INTERVAL_SEC:
				_ping_timer = 0.0
				_ws.put_packet(PackedByteArray([0xC0, 0x00]))
		return

	if st == WebSocketPeer.STATE_CLOSED:
		_handle_drop()


func close() -> void:
	_closed_explicitly = true
	is_mqtt_connected = false
	_connect_sent = false
	_rx_buf.clear()
	if _ws != null:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_ws.put_packet(PackedByteArray([0xE0, 0x00]))
			_ws.close(1000, "bye")
		_ws = null


func _handle_drop() -> void:
	var was_active: bool = is_mqtt_connected or _ws != null
	is_mqtt_connected = false
	_connect_sent = false
	_rx_buf.clear()
	if _ws != null:
		_ws.close()
		_ws = null
	if was_active and not _closed_explicitly:
		disconnected.emit()


func _send_connect() -> void:
	if _ws == null:
		return
	var cid_bytes: PackedByteArray = client_id.to_utf8_buffer()
	var body := PackedByteArray([
		0x00, 0x04, 77, 81, 84, 84, # "MQTT"
		0x04, # MQTT 3.1.1
		0x02, # Clean session
		(KEEPALIVE_SEC >> 8) & 0xFF,
		KEEPALIVE_SEC & 0xFF,
	])
	_append_u16_be(body, cid_bytes.size())
	body.append_array(cid_bytes)

	var pkt := PackedByteArray()
	pkt.append(0x10)
	_append_var_len(pkt, body.size())
	pkt.append_array(body)
	_ws.put_packet(pkt)


func _send_subscribe(topic: String) -> void:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var pid: int = _next_packet_id
	_next_packet_id = (_next_packet_id % 65535) + 1
	var t_bytes: PackedByteArray = topic.to_utf8_buffer()
	var body := PackedByteArray()
	_append_u16_be(body, pid)
	_append_u16_be(body, t_bytes.size())
	body.append_array(t_bytes)
	body.append(0x00) # QoS 0

	var pkt := PackedByteArray()
	pkt.append(0x82)
	_append_var_len(pkt, body.size())
	pkt.append_array(body)
	_ws.put_packet(pkt)


func _process_rx_buffer() -> void:
	while _rx_buf.size() >= 2:
		var b0: int = _rx_buf[0]
		var mult: int = 1
		var rem_len: int = 0
		var idx: int = 1
		var complete_len: bool = false
		while idx < _rx_buf.size() and idx <= 4:
			var digit: int = _rx_buf[idx]
			rem_len += (digit & 0x7F) * mult
			idx += 1
			if (digit & 0x80) == 0:
				complete_len = true
				break
			mult *= 128

		if not complete_len:
			if idx > 4:
				_rx_buf.clear()
			return

		var total_len: int = idx + rem_len
		if _rx_buf.size() < total_len:
			return

		var pkt_body: PackedByteArray = _rx_buf.slice(idx, total_len)
		_rx_buf = _rx_buf.slice(total_len)
		_dispatch_mqtt_packet(b0, pkt_body)


func _dispatch_mqtt_packet(b0: int, body: PackedByteArray) -> void:
	var ptype: int = b0 & 0xF0
	match ptype:
		0x20: # CONNACK
			if body.size() >= 2 and body[1] == 0:
				is_mqtt_connected = true
				_ping_timer = 0.0
				for t: String in _subscriptions:
					_send_subscribe(t)
				connected.emit()
			else:
				_handle_drop()
		0x30: # PUBLISH
			if body.size() < 2:
				return
			var topic_len: int = (body[0] << 8) | body[1]
			var pos: int = 2 + topic_len
			if pos > body.size():
				return
			var topic: String = body.slice(2, pos).get_string_from_utf8()
			var qos: int = (b0 >> 1) & 0x03
			if qos > 0:
				pos += 2
			if pos > body.size():
				return
			var payload: PackedByteArray = body.slice(pos)
			message_received.emit(topic, payload)
		0xD0: # PINGRESP
			pass
		_:
			pass


static func _append_u16_be(buf: PackedByteArray, val: int) -> void:
	buf.append((val >> 8) & 0xFF)
	buf.append(val & 0xFF)


static func _append_var_len(buf: PackedByteArray, length: int) -> void:
	var x: int = length
	while true:
		var enc: int = x & 0x7F
		x = x >> 7
		if x > 0:
			enc = enc | 0x80
		buf.append(enc)
		if x == 0:
			break
