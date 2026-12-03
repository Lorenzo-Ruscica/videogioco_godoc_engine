class_name PowerGridManager
extends Node3D

var _reconcile_timer: float = 0.0


func _ready() -> void:
	call_deferred("_wire_and_recompute")


func _process(delta: float) -> void:
	_reconcile_timer += delta
	if _reconcile_timer >= 0.1:
		_reconcile_timer = 0.0
		recompute_grid()


func rewire_and_recompute() -> void:
	_wire_and_recompute()


func _wire_and_recompute() -> void:
	for gen: Node in get_tree().get_nodes_in_group("power_generators"):
		if gen.has_signal("state_changed") and not gen.is_connected("state_changed", recompute_grid):
			gen.connect("state_changed", recompute_grid)
	for cons: Node in get_tree().get_nodes_in_group("power_consumers"):
		if cons.has_signal("consumer_changed") and not cons.is_connected("consumer_changed", recompute_grid):
			cons.connect("consumer_changed", recompute_grid)
	for sock: Node in get_tree().get_nodes_in_group("power_sockets"):
		if sock.has_signal("connection_changed") and not sock.is_connected("connection_changed", recompute_grid):
			sock.connect("connection_changed", recompute_grid)
	recompute_grid()


func recompute_grid() -> void:
	var sockets: Array[Node] = get_tree().get_nodes_in_group("power_sockets")
	var cables: Array[Node] = get_tree().get_nodes_in_group("power_cables")
	var generators: Array[Node] = get_tree().get_nodes_in_group("power_generators")
	var consumers: Array[Node] = get_tree().get_nodes_in_group("power_consumers")

	for s_node: Node in sockets:
		if s_node is PowerSocket:
			(s_node as PowerSocket).set_powered_state(false)
	for c_node: Node in cables:
		if c_node is PowerCable:
			var cable := c_node as PowerCable
			cable.is_energized = false
			cable.is_flickering = false

	var powered_consumers: Dictionary = {}
	var cable_generators: Dictionary = {}

	for g_node: Node in generators:
		if not (g_node is PowerGenerator):
			continue
		var gen := g_node as PowerGenerator
		if not gen.breaker_closed:
			gen.set_current_watts(0.0)
			continue

		var queue: Array[PowerSocket] = []
		var visited: Dictionary = {}
		for out_sock: PowerSocket in gen.get_output_sockets():
			if is_instance_valid(out_sock):
				queue.append(out_sock)

		while not queue.is_empty():
			var sock: PowerSocket = queue.pop_front()
			if not is_instance_valid(sock) or visited.has(sock):
				continue
			visited[sock] = true
			sock.set_powered_state(true)

			if sock.attached_plug is CablePlug:
				var plug := sock.attached_plug as CablePlug
				if plug.parent_cable is PowerCable:
					var cable := plug.parent_cable as PowerCable
					cable.is_energized = true
					cable_generators[cable] = gen
					var other_plug: CablePlug = cable.plug_b if plug == cable.plug_a else cable.plug_a
					if is_instance_valid(other_plug) and is_instance_valid(other_plug.attached_socket):
						var next_sock: PowerSocket = other_plug.attached_socket
						if not visited.has(next_sock):
							queue.append(next_sock)

			if sock.role == PowerSocket.Role.INPUT:
				if sock.owner_device is PowerStrip:
					var strip := sock.owner_device as PowerStrip
					for strip_out: PowerSocket in strip.get_output_sockets():
						if not visited.has(strip_out):
							queue.append(strip_out)
				elif sock.owner_device is PowerConsumer:
					var cons := sock.owner_device as PowerConsumer
					powered_consumers[cons] = gen
					if cons.is_demanding_power():
						for cons_out: PowerSocket in cons.get_output_sockets():
							if is_instance_valid(cons_out) and not visited.has(cons_out):
								queue.append(cons_out)

	var gen_watts: Dictionary = {}
	for c_node: Node in powered_consumers.keys():
		if c_node is PowerConsumer:
			var cons := c_node as PowerConsumer
			if cons.is_demanding_power():
				var gen := powered_consumers[cons] as PowerGenerator
				gen_watts[gen] = float(gen_watts.get(gen, 0.0)) + cons.watt_draw

	var gen_high_load: Dictionary = {}
	for g_node: Node in generators:
		if g_node is PowerGenerator:
			var gen := g_node as PowerGenerator
			var total_w: float = float(gen_watts.get(gen, 0.0)) if gen.breaker_closed else 0.0
			gen.set_current_watts(total_w)
			gen_high_load[gen] = gen.breaker_closed and total_w >= gen.max_watts * 0.80

	for c_node: Node in consumers:
		if c_node is PowerConsumer:
			var cons := c_node as PowerConsumer
			if powered_consumers.has(cons) and cons.is_demanding_power():
				var gen := powered_consumers[cons] as PowerGenerator
				cons.set_powered_state(true, bool(gen_high_load.get(gen, false)))
			else:
				cons.set_powered_state(false, false)

	for cable_node: Node in cable_generators.keys():
		if cable_node is PowerCable:
			var gen := cable_generators[cable_node] as PowerGenerator
			(cable_node as PowerCable).is_flickering = bool(gen_high_load.get(gen, false))
