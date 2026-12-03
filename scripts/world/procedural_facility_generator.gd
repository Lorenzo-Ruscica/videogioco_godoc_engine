class_name ProceduralFacilityGenerator
extends Node3D

signal next_round_lever_activated()

enum RoomType {
	SPAWN_BAY,
	CENTRAL_HUB,
	SUBSTATION,
	STORAGE_BAY,
	FLOODED_CHAMBER,
	TURBINE_HALL,
}

const CELL_SIZE: float = 4.0
const CEILING_Y: float = 4.0
const DIRS_CARDINAL: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]

const FLOOR_SCENES: Array[PackedScene] = [
	preload("res://assets/models/environment/FloorTile_Basic.glb"),
	preload("res://assets/models/environment/FloorTile_Basic2.glb"),
]
const WALL_SCENES: Array[PackedScene] = [
	preload("res://assets/models/environment/Wall_1.glb"),
	preload("res://assets/models/environment/Wall_2.glb"),
	preload("res://assets/models/environment/Wall_3.glb"),
	preload("res://assets/models/environment/Wall_4.glb"),
]
const ROOF_SCENES: Array[PackedScene] = [
	preload("res://assets/models/environment/RoofTile_Pipes1.glb"),
	preload("res://assets/models/environment/RoofTile_Pipes2.glb"),
	preload("res://assets/models/environment/RoofTile_OrangeVent.glb"),
	preload("res://assets/models/environment/RoofTile_Vents.glb"),
	preload("res://assets/models/environment/RoofTile_Plate2.glb"),
	preload("res://assets/models/environment/RoofTile_Details.glb"),
]

const DOOR_WALL_SCENE: PackedScene = preload("res://assets/models/environment/DoorDouble_Wall_SideB.glb")
const COL_SMALL_SCENE: PackedScene = preload("res://assets/models/environment/Column_1.glb")
const COL_CORNER_SCENE: PackedScene = preload("res://assets/models/environment/Column_2.glb")
const PIPES_SCENE: PackedScene = preload("res://assets/models/environment/Pipes.glb")
const LIGHT_FIXTURE_SCENE: PackedScene = preload("res://assets/models/environment/Light_Square.glb")

const PROP_SHELF_SCENE: PackedScene = preload("res://assets/models/props/Props_Shelf.glb")
const PROP_SHELF_TALL_SCENE: PackedScene = preload("res://assets/models/props/Props_Shelf_Tall.glb")
const PROP_CRATE_LONG_SCENE: PackedScene = preload("res://assets/models/props/Props_CrateLong.glb")
const PROP_CRATE_SCENE: PackedScene = preload("res://assets/models/props/Props_Crate.glb")
const PROP_CHEST_SCENE: PackedScene = preload("res://assets/models/props/Props_Chest.glb")
const PROP_COMPUTER_SCENE: PackedScene = preload("res://assets/models/props/Props_Computer.glb")
const PROP_COMPUTER_SMALL_SCENE: PackedScene = preload("res://assets/models/props/Props_ComputerSmall.glb")
const PROP_POD_SCENE: PackedScene = preload("res://assets/models/props/Props_Pod.glb")
const PROP_CAPSULE_SCENE: PackedScene = preload("res://assets/models/props/Props_Capsule.glb")
const PROP_VESSEL_SCENE: PackedScene = preload("res://assets/models/props/Props_Vessel_Tall.glb")
const PROP_AC_SCENE: PackedScene = preload("res://assets/models/props/AC.glb")
const PROP_PROPANE_SCENE: PackedScene = preload("res://assets/models/props/PropaneTank.glb")

const GENERATOR_SCENE: PackedScene = preload("res://scenes/electrical/power_generator.tscn")
const POWER_STRIP_SCENE: PackedScene = preload("res://scenes/electrical/power_strip.tscn")
const POWER_CABLE_SCENE: PackedScene = preload("res://scenes/electrical/power_cable.tscn")
const POWER_SOCKET_SCENE: PackedScene = preload("res://scenes/electrical/power_socket.tscn")
const FUSE_SOCKET_SCENE: PackedScene = preload("res://scenes/electrical/fuse_socket.tscn")
const WATER_PUDDLE_SCENE: PackedScene = preload("res://scenes/electrical/water_puddle.tscn")
const INDUSTRIAL_LEVER_SCENE: PackedScene = preload("res://scenes/world/industrial_lever.tscn")

const FUSE_PICKUP_SCENE: PackedScene = preload("res://scenes/items/fuse_pickup.tscn")
const BATTERY_PICKUP_SCENE: PackedScene = preload("res://scenes/items/battery_pack_pickup.tscn")
const FLASHLIGHT_PICKUP_SCENE: PackedScene = preload("res://scenes/items/flashlight_pickup.tscn")
const WALKIE_PICKUP_SCENE: PackedScene = preload("res://scenes/items/walkie_pickup.tscn")

var last_summary: Dictionary = {}
var last_layout: Dictionary = {}
var _spawn_bay_origin: Vector3 = Vector3(0.0, 0.08, 2.0)


func get_player_spawn_transform(player_index: int = 0) -> Transform3D:
	var offset_x: float = float(player_index % 2) * 1.4 - 0.15
	var offset_z: float = float(int(float(player_index) * 0.5)) * 1.4 + 4.0
	var spawn_pos: Vector3 = _spawn_bay_origin + Vector3(offset_x, 0.0, offset_z)
	return Transform3D(Basis.IDENTITY, spawn_pos)


func generate_facility(
	seed_value: int,
	geometry_root: Node3D,
	electrical_root: Node3D,
	props_root: Node3D
) -> Dictionary:
	_clear_children_immediate(geometry_root)
	_clear_children_immediate(electrical_root)
	_clear_children_immediate(props_root)

	var layout: Dictionary = _generate_layout_with_retries(seed_value)
	last_layout = layout
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	_build_architecture(layout, geometry_root, rng)
	_populate_sectors(layout, geometry_root, electrical_root, props_root, rng)

	var rooms: Array = layout.get("rooms", [])
	var cell_zone: Dictionary = layout.get("cell_zone", {})
	var area_m2: int = cell_zone.size() * int(CELL_SIZE * CELL_SIZE)
	last_summary = {
		"seed": seed_value,
		"macro_cells": cell_zone.size(),
		"area_m2": area_m2,
		"room_count": rooms.size(),
		"corridor_cells": _count_corridor_cells(cell_zone),
		"loop_count": int(layout.get("loop_count", 0)),
	}
	return last_summary


func _clear_children_immediate(parent_node: Node) -> void:
	if not is_instance_valid(parent_node):
		return
	var children: Array[Node] = parent_node.get_children()
	for child: Node in children:
		parent_node.remove_child(child)
		child.free()


func _count_corridor_cells(cell_zone: Dictionary) -> int:
	var total: int = 0
	for k: Variant in cell_zone.keys():
		if int(cell_zone[k]) == 1:
			total += 1
	return total


func _edge_key(a: Vector2i, b: Vector2i) -> String:
	if a.x < b.x or (a.x == b.x and a.y < b.y):
		return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y]
	return "%d,%d|%d,%d" % [b.x, b.y, a.x, a.y]


func _cell_to_world(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x) * CELL_SIZE, 0.0, float(cell.y) * CELL_SIZE)


func _wall_basis(dir: Vector2i) -> Basis:
	var inward := Vector3(-float(dir.x), 0.0, -float(dir.y)).normalized()
	var right_v: Vector3 = Vector3.UP.cross(inward).normalized()
	return Basis(right_v, Vector3.UP, inward)


func _generate_layout_with_retries(base_seed: int) -> Dictionary:
	var best_layout: Dictionary = {}
	var best_score: int = -1

	for attempt: int in range(24):
		var candidate: Dictionary = _try_build_layout(base_seed + attempt * 7919)
		var rooms: Array = candidate.get("rooms", [])
		var cells: Dictionary = candidate.get("cell_zone", {})
		var score: int = rooms.size() * 10 + cells.size()
		if score > best_score:
			best_score = score
			best_layout = candidate
		if bool(candidate.get("meets_targets", false)) and cells.size() >= 52:
			return candidate

	return best_layout


func _try_build_layout(attempt_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = attempt_seed

	var cell_zone: Dictionary = {}
	var rooms: Array[Dictionary] = []
	var room_rects: Array[Rect2i] = []
	var door_edges: Dictionary = {}
	var corridor_segments: Array[Vector2i] = []

	# 1. SpawnBay: 3x2 cells (12m x 8m)
	var spawn_rect := Rect2i(-1, 0, 3, 2)
	var spawn_room: Dictionary = _register_room(2, RoomType.SPAWN_BAY, spawn_rect, Vector2i(0, -1), cell_zone, rooms, room_rects)
	_spawn_bay_origin = Vector3(0.0, 0.08, 0.0)

	# 2. North entry corridor from SpawnBay -> CentralHub (2x2 = 8m x 8m)
	var entry_corr_len: int = rng.randi_range(2, 3)
	var jog_dir: int = rng.randi_range(-1, 1)
	var start_cell := Vector2i(0, 0)
	var first_corr := Vector2i(0, -1)
	var cur := first_corr
	var entry_corr: Array[Vector2i] = []
	for step_i: int in range(entry_corr_len):
		entry_corr.append(cur)
		cell_zone[cur] = 1
		corridor_segments.append(cur)
		if step_i == 1 and jog_dir != 0:
			var jog_cell := cur + Vector2i(jog_dir, 0)
			entry_corr.append(jog_cell)
			cell_zone[jog_cell] = 1
			corridor_segments.append(jog_cell)
			cur = jog_cell
		cur += Vector2i(0, -1)

	var hub_top_y: int = cur.y - 1
	var hub_x: int = cur.x - rng.randi_range(0, 1)
	var hub_rect := Rect2i(hub_x, hub_top_y, 2, 2)
	var hub_room: Dictionary = _register_room(3, RoomType.CENTRAL_HUB, hub_rect, Vector2i(0, -1), cell_zone, rooms, room_rects)

	_add_door_edge(start_cell, first_corr, spawn_room, null, door_edges)
	_add_door_edge(cur - Vector2i(0, -1), cur, null, hub_room, door_edges)

	# 3. Primary 3 wings branching from CentralHub -> 3 Substations
	var wing_dirs: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, 0)]
	_shuffle_dirs(wing_dirs, rng)
	var next_room_id: int = 4
	var substation_rooms: Array[Dictionary] = []

	for w_dir: Vector2i in wing_dirs:
		var sizes: Array[Vector2i] = [Vector2i(3, 2), Vector2i(2, 3), Vector2i(3, 3)]
		var sz: Vector2i = sizes[rng.randi_range(0, sizes.size() - 1)]
		var attached: Dictionary = _attach_branch_room(
			hub_room,
			w_dir,
			next_room_id,
			RoomType.SUBSTATION,
			sz,
			rng.randi_range(2, 4),
			rng.randi_range(0, 2),
			cell_zone,
			rooms,
			room_rects,
			door_edges,
			corridor_segments,
			rng
		)
		if not attached.is_empty():
			substation_rooms.append(attached)
			next_room_id += 1

	# 4. TurbineHall attached at the farthest available Substation branch
	var parents_sorted: Array[Dictionary] = substation_rooms.duplicate()
	parents_sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ra := a["rect"] as Rect2i
		var rb := b["rect"] as Rect2i
		var ca := Vector2(ra.position) + Vector2(ra.size) * 0.5
		var cb := Vector2(rb.position) + Vector2(rb.size) * 0.5
		return ca.length_squared() > cb.length_squared()
	)

	var turbine_placed: bool = false
	for parent_room: Dictionary in parents_sorted:
		var candidate_dirs: Array[Vector2i] = DIRS_CARDINAL.duplicate()
		_shuffle_dirs(candidate_dirs, rng)
		for try_dir: Vector2i in candidate_dirs:
			if try_dir == -(parent_room["entry_dir"] as Vector2i):
				continue
			var turbine_res: Dictionary = _attach_branch_room(
				parent_room,
				try_dir,
				next_room_id,
				RoomType.TURBINE_HALL,
				Vector2i(3, 3),
				rng.randi_range(2, 4),
				rng.randi_range(0, 2),
				cell_zone,
				rooms,
				room_rects,
				door_edges,
				corridor_segments,
				rng
			)
			if not turbine_res.is_empty():
				turbine_placed = true
				next_room_id += 1
				break
		if turbine_placed:
			break

	# 5. Add Storage & Flooded chambers off Substations & Hub
	var extra_types: Array[RoomType] = [
		RoomType.FLOODED_CHAMBER,
		RoomType.STORAGE_BAY,
		RoomType.STORAGE_BAY,
		RoomType.FLOODED_CHAMBER,
	]
	var candidate_parents: Array[Dictionary] = [hub_room]
	candidate_parents.append_array(substation_rooms)

	for extra_type: RoomType in extra_types:
		_shuffle_dicts(candidate_parents, rng)
		var placed: bool = false
		for p_room: Dictionary in candidate_parents:
			var dirs: Array[Vector2i] = DIRS_CARDINAL.duplicate()
			_shuffle_dirs(dirs, rng)
			for d: Vector2i in dirs:
				var extra_sz: Vector2i = Vector2i(3, 2) if rng.randf() < 0.5 else Vector2i(2, 3)
				if extra_type == RoomType.STORAGE_BAY and rng.randf() < 0.4:
					extra_sz = Vector2i(2, 2)
				var res: Dictionary = _attach_branch_room(
					p_room,
					d,
					next_room_id,
					extra_type,
					extra_sz,
					rng.randi_range(2, 3),
					rng.randi_range(0, 1),
					cell_zone,
					rooms,
					room_rects,
					door_edges,
					corridor_segments,
					rng
				)
				if not res.is_empty():
					next_room_id += 1
					placed = true
					break
			if placed:
				break

	# 6. Loop Corridor Pass connecting distant wings cleanly
	var loop_count: int = _carve_loop_corridors(rooms, cell_zone, door_edges, corridor_segments, rng)

	var meets: bool = (substation_rooms.size() >= 3 and turbine_placed and rooms.size() >= 8)
	return {
		"cell_zone": cell_zone,
		"rooms": rooms,
		"room_rects": room_rects,
		"door_edges": door_edges,
		"corridor_cells": corridor_segments,
		"loop_count": loop_count,
		"meets_targets": meets,
	}


func _register_room(
	room_id: int,
	room_type: RoomType,
	rect: Rect2i,
	entry_dir: Vector2i,
	cell_zone: Dictionary,
	rooms: Array[Dictionary],
	room_rects: Array[Rect2i]
) -> Dictionary:
	for x: int in range(rect.position.x, rect.end.x):
		for y: int in range(rect.position.y, rect.end.y):
			cell_zone[Vector2i(x, y)] = room_id
	var door_cells: Array[Vector2i] = []
	var room_data: Dictionary = {
		"id": room_id,
		"type": room_type,
		"rect": rect,
		"entry_dir": entry_dir,
		"door_cells": door_cells,
	}
	rooms.append(room_data)
	room_rects.append(rect)
	return room_data


func _add_door_edge(
	a: Vector2i,
	b: Vector2i,
	room_a: Variant,
	room_b: Variant,
	door_edges: Dictionary
) -> void:
	door_edges[_edge_key(a, b)] = true
	if room_a is Dictionary:
		var ra := room_a as Dictionary
		var dca := ra["door_cells"] as Array[Vector2i]
		if not dca.has(a):
			dca.append(a)
	if room_b is Dictionary:
		var rb := room_b as Dictionary
		var dcb := rb["door_cells"] as Array[Vector2i]
		if not dcb.has(b):
			dcb.append(b)


func _get_face_cells(rect: Rect2i, dir: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if dir == Vector2i(0, -1):
		for x: int in range(rect.position.x, rect.end.x):
			cells.append(Vector2i(x, rect.position.y))
	elif dir == Vector2i(0, 1):
		for x: int in range(rect.position.x, rect.end.x):
			cells.append(Vector2i(x, rect.end.y - 1))
	elif dir == Vector2i(-1, 0):
		for y: int in range(rect.position.y, rect.end.y):
			cells.append(Vector2i(rect.position.x, y))
	elif dir == Vector2i(1, 0):
		for y: int in range(rect.position.y, rect.end.y):
			cells.append(Vector2i(rect.end.x - 1, y))
	return cells


func _attach_branch_room(
	parent_room: Dictionary,
	primary_dir: Vector2i,
	new_room_id: int,
	room_type: RoomType,
	room_size: Vector2i,
	straight_len: int,
	turn_len: int,
	cell_zone: Dictionary,
	rooms: Array[Dictionary],
	room_rects: Array[Rect2i],
	door_edges: Dictionary,
	corridor_segments: Array[Vector2i],
	rng: RandomNumberGenerator
) -> Dictionary:
	var parent_rect := parent_room["rect"] as Rect2i
	var face_cells: Array[Vector2i] = _get_face_cells(parent_rect, primary_dir)
	var used_doors := parent_room["door_cells"] as Array[Vector2i]
	var candidate_starts: Array[Vector2i] = []
	for fc: Vector2i in face_cells:
		if not used_doors.has(fc):
			candidate_starts.append(fc)
	if candidate_starts.is_empty():
		return {}

	_shuffle_vec2i(candidate_starts, rng)
	var perp_a := Vector2i(-primary_dir.y, primary_dir.x)
	var perp_b := Vector2i(primary_dir.y, -primary_dir.x)
	var turn_options: Array[Vector2i] = [perp_a, perp_b]
	if rng.randf() >= 0.5:
		turn_options = [perp_b, perp_a]

	for start_cell: Vector2i in candidate_starts:
		for turn_dir: Vector2i in turn_options:
			var path: Array[Vector2i] = []
			var ok: bool = true
			var cur := start_cell
			for i: int in range(straight_len):
				cur += primary_dir
				if cell_zone.has(cur) or _touches_unrelated_room(cur, int(parent_room["id"]), cell_zone):
					ok = false
					break
				path.append(cur)
			if not ok:
				continue

			var final_dir := primary_dir
			if turn_len > 0:
				final_dir = turn_dir
				for j: int in range(turn_len):
					cur += turn_dir
					if cell_zone.has(cur) or _touches_unrelated_room(cur, int(parent_room["id"]), cell_zone):
						ok = false
						break
					path.append(cur)
			if not ok or path.is_empty():
				continue

			var end_corr: Vector2i = path[path.size() - 1]
			var entry_cell: Vector2i = end_corr + final_dir
			if cell_zone.has(entry_cell):
				continue

			var rects_to_try: Array[Rect2i] = _candidate_rects_at_entry(entry_cell, final_dir, room_size, rng)
			for cand_rect: Rect2i in rects_to_try:
				if _is_rect_free(cand_rect, cell_zone, room_rects):
					for pc: Vector2i in path:
						cell_zone[pc] = 1
						corridor_segments.append(pc)
					var created: Dictionary = _register_room(new_room_id, room_type, cand_rect, final_dir, cell_zone, rooms, room_rects)
					_add_door_edge(start_cell, path[0], parent_room, null, door_edges)
					_add_door_edge(end_corr, entry_cell, null, created, door_edges)
					return created
	return {}


func _touches_unrelated_room(cell: Vector2i, allowed_room_id: int, cell_zone: Dictionary) -> bool:
	for d: Vector2i in DIRS_CARDINAL:
		var nb := cell + d
		if cell_zone.has(nb):
			var z: int = int(cell_zone[nb])
			if z >= 2 and z != allowed_room_id:
				return true
	return false


func _candidate_rects_at_entry(entry_cell: Vector2i, dir: Vector2i, size: Vector2i, rng: RandomNumberGenerator) -> Array[Rect2i]:
	var results: Array[Rect2i] = []
	var offsets: Array[int] = [0, 1, -1, 2]
	_shuffle_ints(offsets, rng)

	for off: int in offsets:
		var origin := Vector2i.ZERO
		if dir == Vector2i(0, -1):
			origin = Vector2i(entry_cell.x - int(float(size.x) * 0.5) + off, entry_cell.y - size.y + 1)
		elif dir == Vector2i(0, 1):
			origin = Vector2i(entry_cell.x - int(float(size.x) * 0.5) + off, entry_cell.y)
		elif dir == Vector2i(-1, 0):
			origin = Vector2i(entry_cell.x - size.x + 1, entry_cell.y - int(float(size.y) * 0.5) + off)
		else:
			origin = Vector2i(entry_cell.x, entry_cell.y - int(float(size.y) * 0.5) + off)
		var r := Rect2i(origin, size)
		if r.has_point(entry_cell):
			results.append(r)
	return results


func _is_rect_free(cand: Rect2i, cell_zone: Dictionary, room_rects: Array[Rect2i]) -> bool:
	var padded: Rect2i = cand.grow(1)
	for existing: Rect2i in room_rects:
		if padded.intersects(existing):
			return false
	for x: int in range(cand.position.x, cand.end.x):
		for y: int in range(cand.position.y, cand.end.y):
			if cell_zone.has(Vector2i(x, y)):
				return false
	return true


func _carve_loop_corridors(
	rooms: Array[Dictionary],
	cell_zone: Dictionary,
	door_edges: Dictionary,
	corridor_segments: Array[Vector2i],
	rng: RandomNumberGenerator
) -> int:
	var loops_added: int = 0
	var candidate_rooms: Array[Dictionary] = []
	for r: Dictionary in rooms:
		if int(r["type"]) != RoomType.SPAWN_BAY:
			candidate_rooms.append(r)
	_shuffle_dicts(candidate_rooms, rng)

	for i: int in range(candidate_rooms.size()):
		if loops_added >= 2:
			break
		for j: int in range(i + 1, candidate_rooms.size()):
			var ra := candidate_rooms[i]
			var rb := candidate_rooms[j]
			var carved: Array[Vector2i] = _try_l_corridor_between(ra, rb, cell_zone, rng)
			if carved.size() >= 2:
				var a_cell := carved[0]
				var b_cell := carved[carved.size() - 1]
				for k: int in range(1, carved.size() - 1):
					var c := carved[k]
					cell_zone[c] = 1
					corridor_segments.append(c)
				_add_door_edge(a_cell, carved[1], ra, null, door_edges)
				_add_door_edge(carved[carved.size() - 2], b_cell, null, rb, door_edges)
				loops_added += 1
				break
	return loops_added


func _try_l_corridor_between(ra: Dictionary, rb: Dictionary, cell_zone: Dictionary, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var rect_a := ra["rect"] as Rect2i
	var rect_b := rb["rect"] as Rect2i
	var used_a := ra["door_cells"] as Array[Vector2i]
	var used_b := rb["door_cells"] as Array[Vector2i]

	var border_a: Array[Vector2i] = _outer_ring_cells(rect_a, used_a)
	var border_b: Array[Vector2i] = _outer_ring_cells(rect_b, used_b)
	_shuffle_vec2i(border_a, rng)
	_shuffle_vec2i(border_b, rng)

	for ca: Vector2i in border_a:
		for cb: Vector2i in border_b:
			var manhattan: int = absi(ca.x - cb.x) + absi(ca.y - cb.y)
			if manhattan < 4 or manhattan > 9:
				continue
			for x_first: bool in [true, false]:
				var path: Array[Vector2i] = _trace_l_path(ca, cb, x_first)
				if _is_clean_loop_path(path, cell_zone):
					return path
	return []


func _outer_ring_cells(rect: Rect2i, excluded: Array[Vector2i]) -> Array[Vector2i]:
	var res: Array[Vector2i] = []
	for d: Vector2i in DIRS_CARDINAL:
		for c: Vector2i in _get_face_cells(rect, d):
			if not excluded.has(c) and not res.has(c):
				res.append(c)
	return res


func _trace_l_path(a: Vector2i, b: Vector2i, x_first: bool) -> Array[Vector2i]:
	var pts: Array[Vector2i] = [a]
	var cur := a
	if x_first:
		var step_x: int = 1 if b.x > cur.x else -1
		while cur.x != b.x:
			cur.x += step_x
			pts.append(cur)
		var step_y: int = 1 if b.y > cur.y else -1
		while cur.y != b.y:
			cur.y += step_y
			pts.append(cur)
	else:
		var step_y: int = 1 if b.y > cur.y else -1
		while cur.y != b.y:
			cur.y += step_y
			pts.append(cur)
		var step_x: int = 1 if b.x > cur.x else -1
		while cur.x != b.x:
			cur.x += step_x
			pts.append(cur)
	return pts


func _is_clean_loop_path(path: Array[Vector2i], cell_zone: Dictionary) -> bool:
	if path.size() < 4:
		return false
	for idx: int in range(1, path.size() - 1):
		var c: Vector2i = path[idx]
		if cell_zone.has(c):
			return false
		# Prevent grazing against room walls adjacent to intermediate cells
		for d: Vector2i in DIRS_CARDINAL:
			var nb := c + d
			if nb == path[0] or nb == path[path.size() - 1]:
				continue
			if cell_zone.has(nb) and int(cell_zone[nb]) >= 2:
				return false
	return true


func _build_architecture(layout: Dictionary, geometry_root: Node3D, rng: RandomNumberGenerator) -> void:
	var cell_zone: Dictionary = layout["cell_zone"]
	var door_edges: Dictionary = layout["door_edges"]
	var rooms: Array = layout["rooms"]

	var floors_node := Node3D.new()
	floors_node.name = "Floors"
	geometry_root.add_child(floors_node)

	var ceilings_node := Node3D.new()
	ceilings_node.name = "Ceilings"
	geometry_root.add_child(ceilings_node)

	var walls_node := Node3D.new()
	walls_node.name = "Walls"
	geometry_root.add_child(walls_node)

	var doors_node := Node3D.new()
	doors_node.name = "Doorways"
	geometry_root.add_child(doors_node)

	var struct_node := Node3D.new()
	struct_node.name = "Structure"
	geometry_root.add_child(struct_node)

	var static_body := StaticBody3D.new()
	static_body.name = "FacilityStaticBody"
	static_body.collision_layer = 1
	static_body.collision_mask = 0
	geometry_root.add_child(static_body)

	var min_x: int = 9999
	var max_x: int = -9999
	var min_y: int = 9999
	var max_y: int = -9999

	var seen_doors: Dictionary = {}
	var seen_wall_colliders: Dictionary = {}

	var wall_shape := BoxShape3D.new()
	wall_shape.size = Vector3(CELL_SIZE + 0.2, 4.4, 0.3)

	var jamb_shape := BoxShape3D.new()
	jamb_shape.size = Vector3(0.7, 4.4, 0.35)

	var lintel_shape := BoxShape3D.new()
	lintel_shape.size = Vector3(2.6, 1.6, 0.35)

	var col_shape := BoxShape3D.new()
	col_shape.size = Vector3(0.55, 4.0, 0.55)

	for cell_var: Variant in cell_zone.keys():
		var c := cell_var as Vector2i
		min_x = mini(min_x, c.x)
		max_x = maxi(max_x, c.x)
		min_y = mini(min_y, c.y)
		max_y = maxi(max_y, c.y)

		var zone_id: int = int(cell_zone[c])
		var center: Vector3 = _cell_to_world(c)

		# 2x2 sub-tiles for floor and ceiling
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var sub_offset := Vector3(sx, 0.0, sz)
				var f_idx: int = absi(c.x + c.y + int(sx > 0.0) + int(sz > 0.0)) % FLOOR_SCENES.size()
				var floor_tile := FLOOR_SCENES[f_idx].instantiate() as Node3D
				floor_tile.position = center + sub_offset
				floors_node.add_child(floor_tile)

				var r_idx: int = rng.randi_range(0, ROOF_SCENES.size() - 1)
				var roof_tile := ROOF_SCENES[r_idx].instantiate() as Node3D
				roof_tile.transform = Transform3D(Basis.from_euler(Vector3(PI, 0.0, 0.0)), center + sub_offset + Vector3(0.0, CEILING_Y, 0.0))
				ceilings_node.add_child(roof_tile)

		for dir: Vector2i in DIRS_CARDINAL:
			var nb := c + dir
			var e_key: String = _edge_key(c, nb)
			var edge_pos: Vector3 = center + Vector3(float(dir.x) * 2.0, 0.0, float(dir.y) * 2.0)
			var wall_b: Basis = _wall_basis(dir)
			var inward := wall_b.z

			if not cell_zone.has(nb):
				var wall_inst := WALL_SCENES[rng.randi_range(0, WALL_SCENES.size() - 1)].instantiate() as Node3D
				wall_inst.transform = Transform3D(wall_b, edge_pos)
				walls_node.add_child(wall_inst)

				if rng.randf() < 0.25:
					var pipes := PIPES_SCENE.instantiate() as Node3D
					pipes.transform = Transform3D(wall_b, edge_pos + inward * 0.05 + Vector3(0.0, -0.42, 0.0))
					struct_node.add_child(pipes)

				if not seen_wall_colliders.has(e_key):
					seen_wall_colliders[e_key] = true
					_add_collider(static_body, wall_shape, Transform3D(wall_b, edge_pos - inward * 0.15 + Vector3(0.0, 2.1, 0.0)))
			else:
				var nb_zone: int = int(cell_zone[nb])
				if nb_zone != zone_id:
					if door_edges.has(e_key):
						if not seen_doors.has(e_key):
							seen_doors[e_key] = true
							var back_b := Basis(-wall_b.x, Vector3.UP, -inward)
							var door_a := DOOR_WALL_SCENE.instantiate() as Node3D
							door_a.transform = Transform3D(wall_b, edge_pos + inward * 0.04)
							doors_node.add_child(door_a)

							var door_b := DOOR_WALL_SCENE.instantiate() as Node3D
							door_b.transform = Transform3D(back_b, edge_pos - inward * 0.04)
							doors_node.add_child(door_b)

							for side_sign: float in [-1.0, 1.0]:
								var col_jamb := COL_SMALL_SCENE.instantiate() as Node3D
								col_jamb.position = edge_pos + wall_b.x * (1.88 * side_sign) + inward * 0.15
								struct_node.add_child(col_jamb)

							_add_collider(static_body, jamb_shape, Transform3D(wall_b, edge_pos - wall_b.x * 1.65 + Vector3(0.0, 2.1, 0.0)))
							_add_collider(static_body, jamb_shape, Transform3D(wall_b, edge_pos + wall_b.x * 1.65 + Vector3(0.0, 2.1, 0.0)))
							_add_collider(static_body, lintel_shape, Transform3D(wall_b, edge_pos + Vector3(0.0, 3.55, 0.0)))
					else:
						var part_wall := WALL_SCENES[rng.randi_range(0, WALL_SCENES.size() - 1)].instantiate() as Node3D
						part_wall.transform = Transform3D(wall_b, edge_pos + inward * 0.04)
						walls_node.add_child(part_wall)
						if not seen_wall_colliders.has(e_key):
							seen_wall_colliders[e_key] = true
							_add_collider(static_body, wall_shape, Transform3D(wall_b, edge_pos + Vector3(0.0, 2.1, 0.0)))

		# Subtle rib columns along straight corridors
		if zone_id == 1:
			var n_open: bool = cell_zone.has(c + Vector2i(0, -1))
			var s_open: bool = cell_zone.has(c + Vector2i(0, 1))
			var e_open: bool = cell_zone.has(c + Vector2i(1, 0))
			var w_open: bool = cell_zone.has(c + Vector2i(-1, 0))
			if n_open and s_open and not e_open and not w_open and posmod(c.y, 2) == 0:
				for sx: float in [-1.75, 1.75]:
					var rib := COL_SMALL_SCENE.instantiate() as Node3D
					rib.position = center + Vector3(sx, 0.0, 0.0)
					struct_node.add_child(rib)
			elif e_open and w_open and not n_open and not s_open and posmod(c.x, 2) == 0:
				for sz: float in [-1.75, 1.75]:
					var rib := COL_SMALL_SCENE.instantiate() as Node3D
					rib.position = center + Vector3(0.0, 0.0, sz)
					struct_node.add_child(rib)

	# Room corner columns
	for r_var: Variant in rooms:
		var r := r_var as Dictionary
		var rect := r["rect"] as Rect2i
		var x0: float = float(rect.position.x) * CELL_SIZE - 2.0 + 0.32
		var x1: float = float(rect.end.x - 1) * CELL_SIZE + 2.0 - 0.32
		var z0: float = float(rect.position.y) * CELL_SIZE - 2.0 + 0.32
		var z1: float = float(rect.end.y - 1) * CELL_SIZE + 2.0 - 0.32
		for cx: float in [x0, x1]:
			for cz: float in [z0, z1]:
				var col := COL_CORNER_SCENE.instantiate() as Node3D
				col.position = Vector3(cx, 0.0, cz)
				struct_node.add_child(col)
				_add_collider(static_body, col_shape, Transform3D(Basis.IDENTITY, Vector3(cx, 2.0, cz)))

	# Continuous merged floor + ceiling slab colliders
	var world_min_x: float = float(min_x) * CELL_SIZE - 4.0
	var world_max_x: float = float(max_x) * CELL_SIZE + 4.0
	var world_min_z: float = float(min_y) * CELL_SIZE - 4.0
	var world_max_z: float = float(max_y) * CELL_SIZE + 4.0
	var span_x: float = (world_max_x - world_min_x) + 8.0
	var span_z: float = (world_max_z - world_min_z) + 8.0
	var mid_x: float = (world_min_x + world_max_x) * 0.5
	var mid_z: float = (world_min_z + world_max_z) * 0.5

	var floor_slab := BoxShape3D.new()
	floor_slab.size = Vector3(span_x, 0.3, span_z)
	_add_collider(static_body, floor_slab, Transform3D(Basis.IDENTITY, Vector3(mid_x, -0.15, mid_z)))

	var ceil_slab := BoxShape3D.new()
	ceil_slab.size = Vector3(span_x, 0.3, span_z)
	_add_collider(static_body, ceil_slab, Transform3D(Basis.IDENTITY, Vector3(mid_x, CEILING_Y + 0.15, mid_z)))


func _add_collider(body: StaticBody3D, shape: Shape3D, xform: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xform
	body.add_child(cs)


func _find_free_wall_slots(room: Dictionary, cell_zone: Dictionary, door_edges: Dictionary) -> Array[Dictionary]:
	var rect := room["rect"] as Rect2i
	var door_cells := room["door_cells"] as Array[Vector2i]
	var room_id: int = int(room["id"])
	var slots: Array[Dictionary] = []

	for d: Vector2i in DIRS_CARDINAL:
		for c: Vector2i in _get_face_cells(rect, d):
			if door_cells.has(c):
				continue
			var nb := c + d
			var e_key: String = _edge_key(c, nb)
			if door_edges.has(e_key):
				continue
			if not cell_zone.has(nb) or int(cell_zone[nb]) != room_id:
				slots.append({
					"cell": c,
					"dir": d,
				})
	return slots


func _populate_sectors(
	layout: Dictionary,
	geometry_root: Node3D,
	electrical_root: Node3D,
	props_root: Node3D,
	rng: RandomNumberGenerator
) -> void:
	var cell_zone: Dictionary = layout["cell_zone"]
	var door_edges: Dictionary = layout["door_edges"]
	var rooms: Array = layout["rooms"]
	var corridor_cells: Array = layout["corridor_cells"]

	var static_body := geometry_root.get_node_or_null("FacilityStaticBody") as StaticBody3D
	var sector_nodes := Node3D.new()
	sector_nodes.name = "SectorEquipment"
	geometry_root.add_child(sector_nodes)

	for r_var: Variant in rooms:
		var room := r_var as Dictionary
		var r_type: int = int(room["type"])
		match r_type:
			RoomType.SPAWN_BAY:
				_dress_spawn_bay(room, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root)
			RoomType.CENTRAL_HUB:
				_dress_central_hub(room, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root, rng)
			RoomType.SUBSTATION:
				_dress_substation(room, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root, rng)
			RoomType.STORAGE_BAY:
				_dress_storage_or_flooded(room, false, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root, rng)
			RoomType.FLOODED_CHAMBER:
				_dress_storage_or_flooded(room, true, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root, rng)
			RoomType.TURBINE_HALL:
				_dress_turbine_hall(room, cell_zone, door_edges, sector_nodes, static_body, electrical_root, props_root, rng)

	# Add 2-3 procedural WaterPuddle + damaged cable hazards in corridors away from SpawnBay
	var hazard_candidates: Array[Vector2i] = []
	for c_var: Variant in corridor_cells:
		var c := c_var as Vector2i
		if c.y <= -2:
			hazard_candidates.append(c)
	_shuffle_vec2i(hazard_candidates, rng)
	var placed_corridor_hazards: int = 0
	var prev_hazard_cells: Array[Vector2i] = []
	for hc: Vector2i in hazard_candidates:
		if placed_corridor_hazards >= 3:
			break
		var too_close: bool = false
		for prev_c: Vector2i in prev_hazard_cells:
			if absi(hc.x - prev_c.x) + absi(hc.y - prev_c.y) < 4:
				too_close = true
				break
		if too_close:
			continue
		prev_hazard_cells.append(hc)
		_spawn_puddle_and_damaged_cable(_cell_to_world(hc), electrical_root, rng)
		placed_corridor_hazards += 1


func _create_ceiling_light_pair(
	parent: Node3D,
	world_pos: Vector3,
	color: Color,
	energy: float,
	omni_range: float,
	lit_on_start: bool
) -> Dictionary:
	var fixture := LIGHT_FIXTURE_SCENE.instantiate() as Node3D
	fixture.set_script(preload("res://scripts/world/light_fixture.gd"))
	fixture.set("lamp_color", color)
	fixture.set("emission_energy", energy)
	fixture.set("lit_on_start", lit_on_start)
	fixture.transform = Transform3D(Basis.from_euler(Vector3(PI, 0.0, 0.0)), Vector3(world_pos.x, CEILING_Y - 0.02, world_pos.z))
	parent.add_child(fixture)

	var omni := OmniLight3D.new()
	omni.position = Vector3(world_pos.x, CEILING_Y - 0.65, world_pos.z)
	omni.light_color = color
	omni.light_energy = energy
	omni.omni_range = omni_range
	omni.omni_attenuation = 1.5
	omni.shadow_enabled = true
	omni.distance_fade_enabled = true
	omni.distance_fade_begin = 22.0
	omni.distance_fade_length = 8.0
	omni.visible = lit_on_start
	parent.add_child(omni)
	return {
		"fixture": fixture,
		"light": omni,
	}


func _place_solid_prop(
	scene: PackedScene,
	parent: Node3D,
	body: StaticBody3D,
	xform: Transform3D,
	col_size: Vector3,
	col_y_offset: float
) -> Node3D:
	var prop := scene.instantiate() as Node3D
	prop.transform = xform
	parent.add_child(prop)
	if is_instance_valid(body) and col_size != Vector3.ZERO:
		var box := BoxShape3D.new()
		box.size = col_size
		var col_xform := Transform3D(xform.basis.orthonormalized(), xform.origin + Vector3(0.0, col_y_offset, 0.0))
		_add_collider(body, box, col_xform)
	return prop


func _spawn_item(scene: PackedScene, parent: Node3D, pos: Vector3, yaw_rad: float = 0.0) -> Node3D:
	var item := scene.instantiate() as Node3D
	item.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw_rad, 0.0)), pos)
	parent.add_child(item)
	return item


func _spawn_cable(parent: Node3D, pos: Vector3, max_len: float = 15.0, damaged: bool = false, plug_a_off: Vector3 = Vector3(-0.55, 0.14, 0.0), plug_b_off: Vector3 = Vector3(0.55, 0.14, 0.0), yaw: float = 0.0) -> PowerCable:
	var cable := POWER_CABLE_SCENE.instantiate() as PowerCable
	cable.max_length = max_len
	cable.is_damaged = damaged
	cable.use_custom_plug_offsets = true
	cable.initial_plug_a_offset = plug_a_off
	cable.initial_plug_b_offset = plug_b_off
	cable.transform = Transform3D(Basis.from_euler(Vector3(0.0, yaw, 0.0)), pos)
	parent.add_child(cable)
	return cable


func _spawn_puddle_and_damaged_cable(center_pos: Vector3, electrical_root: Node3D, rng: RandomNumberGenerator) -> void:
	var puddle := WATER_PUDDLE_SCENE.instantiate() as Node3D
	puddle.position = Vector3(center_pos.x, 0.0, center_pos.z)
	electrical_root.add_child(puddle)

	var angle: float = rng.randf_range(-0.6, 0.6)
	var span := Vector3(cos(angle), 0.0, sin(angle)) * 2.2
	_spawn_cable(
		electrical_root,
		Vector3(center_pos.x, 0.0, center_pos.z),
		12.5,
		true,
		-span + Vector3(0.0, 0.15, 0.0),
		span + Vector3(0.0, 0.15, 0.0),
		0.0
	)


func _dress_spawn_bay(
	room: Dictionary,
	cell_zone: Dictionary,
	door_edges: Dictionary,
	sector_nodes: Node3D,
	body: StaticBody3D,
	electrical_root: Node3D,
	props_root: Node3D
) -> void:
	# Always safe, warm sodium lighting
	_create_ceiling_light_pair(sector_nodes, Vector3(-2.5, 0.0, 2.0), Color("#FFD27D"), 2.2, 8.8, true)
	_create_ceiling_light_pair(sector_nodes, Vector3(2.5, 0.0, 2.0), Color("#FFD27D"), 2.2, 8.8, true)

	# East side: MainGenerator + starter cables & strips
	var gen := GENERATOR_SCENE.instantiate() as PowerGenerator
	gen.max_watts = 2400.0
	gen.transform = Transform3D(Basis.from_euler(Vector3(0.0, -PI * 0.25, 0.0)), Vector3(3.8, 0.0, 1.6))
	electrical_root.add_child(gen)

	for strip_x: float in [-1.1, 1.4]:
		var strip := POWER_STRIP_SCENE.instantiate() as Node3D
		strip.position = Vector3(strip_x, 0.04, 3.3)
		electrical_root.add_child(strip)

	var cable_spots: Array[Vector3] = [
		Vector3(1.8, 0.15, 1.8),
		Vector3(0.6, 0.15, 2.1),
		Vector3(-0.7, 0.15, 1.9),
		Vector3(2.4, 0.15, 4.1),
	]
	for idx: int in range(cable_spots.size()):
		_spawn_cable(electrical_root, cable_spots[idx], 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), float(idx) * 0.45)

	# West workbenches + starter gear (2 fuses, battery pack, flashlight, walkie-talkie)
	_place_solid_prop(
		PROP_CRATE_LONG_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)), Vector3(-2.85, 0.0, 2.2)),
		Vector3(2.55, 0.77, 0.8),
		0.385
	)
	_place_solid_prop(
		PROP_CRATE_LONG_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)), Vector3(-2.85, 0.0, 3.6)),
		Vector3(2.55, 0.77, 0.8),
		0.385
	)

	_spawn_item(FUSE_PICKUP_SCENE, props_root, Vector3(-2.85, 0.80, 1.65), 0.1)
	_spawn_item(FUSE_PICKUP_SCENE, props_root, Vector3(-2.85, 0.80, 2.25), -0.3)
	_spawn_item(BATTERY_PICKUP_SCENE, props_root, Vector3(-2.85, 0.80, 2.85), 0.25)
	_spawn_item(FLASHLIGHT_PICKUP_SCENE, props_root, Vector3(-2.85, 0.80, 3.55), -0.4)
	_spawn_item(WALKIE_PICKUP_SCENE, props_root, Vector3(-2.70, 0.80, 4.15), 0.7)

	# Decorative side shelves/crates matching SpawnBay edges
	_place_solid_prop(
		PROP_SHELF_TALL_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3(-4.6, 0.0, 5.2)),
		Vector3(2.0, 3.1, 0.8),
		1.55
	)
	_place_solid_prop(
		PROP_SHELF_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)), Vector3(-5.2, 0.0, 2.4)),
		Vector3(1.8, 2.5, 0.8),
		1.25
	)
	_place_solid_prop(
		PROP_CHEST_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, -PI * 0.5, 0.0)), Vector3(4.6, 0.0, 4.4)),
		Vector3(1.3, 0.65, 0.9),
		0.32
	)
	_place_solid_prop(
		PROP_CRATE_SCENE,
		sector_nodes,
		body,
		Transform3D(Basis.from_euler(Vector3(0.0, 0.35, 0.0)), Vector3(4.6, 0.0, 2.9)),
		Vector3(0.85, 0.8, 0.85),
		0.40
	)
	_place_solid_prop(
		PROP_PROPANE_SCENE,
		sector_nodes,
		null,
		Transform3D(Basis.from_euler(Vector3(0.0, 0.3, 0.0)), Vector3(3.7, 0.42, 4.8)).scaled_local(Vector3(0.6, 0.6, 0.6)),
		Vector3.ZERO,
		0.0
	)

	# Rear South Bulkhead: Diegetic "New Round / Shift" Hold-E Console
	var console_pos := Vector3(1.4, 0.0, 5.25)
	var console_xform := Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), console_pos)
	var console_prop := _place_solid_prop(
		PROP_COMPUTER_SMALL_SCENE,
		sector_nodes,
		body,
		console_xform,
		Vector3(0.85, 1.45, 0.7),
		0.72
	)

	var beacon := LIGHT_FIXTURE_SCENE.instantiate() as Node3D
	beacon.set_script(preload("res://scripts/world/light_fixture.gd"))
	beacon.set("lamp_color", Color("#FF9800"))
	beacon.set("emission_energy", 2.8)
	beacon.set("lit_on_start", true)
	beacon.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 1.55, 0.0))
	beacon.scale = Vector3(0.45, 0.45, 0.45)
	console_prop.add_child(beacon)

	var shift_area := Interactable.new()
	shift_area.name = "NewRoundInteractable"
	shift_area.hold_duration = 1.5
	var highlight_paths: Array[NodePath] = [NodePath("..")]
	shift_area.highlight_meshes = highlight_paths
	shift_area.collision_layer = 4
	shift_area.collision_mask = 0
	shift_area.monitoring = false
	var shift_shape := CollisionShape3D.new()
	var shift_box := BoxShape3D.new()
	shift_box.size = Vector3(1.0, 1.6, 1.0)
	shift_shape.shape = shift_box
	shift_shape.position = Vector3(0.0, 0.85, 0.0)
	shift_area.add_child(shift_shape)
	console_prop.add_child(shift_area)
	shift_area.connect("hold_completed", func(_interactor: Node3D) -> void:
		next_round_lever_activated.emit()
	)

	# Ignore unused params cleanly if SpawnBay has fixed curated layout
	if room.is_empty() or cell_zone.is_empty() or door_edges.is_empty():
		return


func _dress_central_hub(
	room: Dictionary,
	cell_zone: Dictionary,
	door_edges: Dictionary,
	sector_nodes: Node3D,
	body: StaticBody3D,
	electrical_root: Node3D,
	props_root: Node3D,
	rng: RandomNumberGenerator
) -> void:
	var rect := room["rect"] as Rect2i
	var center := Vector3(
		(float(rect.position.x) + float(rect.size.x - 1) * 0.5) * CELL_SIZE,
		0.0,
		(float(rect.position.y) + float(rect.size.y - 1) * 0.5) * CELL_SIZE
	)

	var light_pair: Dictionary = _create_ceiling_light_pair(sector_nodes, center, Color("#FFD27D"), 2.0, 12.0, false)
	var slots: Array[Dictionary] = _find_free_wall_slots(room, cell_zone, door_edges)
	_shuffle_dicts(slots, rng)

	var relay_xform := Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.0, -1.6))
	if not slots.is_empty():
		var slot: Dictionary = slots[0]
		var sc := _cell_to_world(slot["cell"] as Vector2i)
		var d0 := slot["dir"] as Vector2i
		var b := _wall_basis(d0)
		relay_xform = Transform3D(b, sc + Vector3(float(d0.x), 0.0, float(d0.y)) * 1.38)

	_place_solid_prop(PROP_COMPUTER_SMALL_SCENE, sector_nodes, body, relay_xform, Vector3(0.85, 1.4, 0.65), 0.70)

	var relay := PowerConsumer.new()
	relay.name = "HubRelayConsumer"
	relay.consumer_name = "HubRelay"
	relay.watt_draw = 120.0
	relay.requires_fuse = false
	relay.switch_starts_on = true
	relay.transform = Transform3D(relay_xform.basis, relay_xform.origin + Vector3(0.0, 0.95, 0.0))

	var in_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
	in_sock.role = PowerSocket.Role.INPUT
	in_sock.socket_label = "hub_in"
	in_sock.position = Vector3(-0.35, 0.12, 0.42)
	in_sock.scale = Vector3(0.8, 0.8, 0.8)
	relay.add_child(in_sock)

	for out_i: int in range(3):
		var out_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
		out_sock.role = PowerSocket.Role.OUTPUT
		out_sock.socket_label = "hub_out_%d" % (out_i + 1)
		out_sock.position = Vector3(0.0 + float(out_i - 1) * 0.28, -0.15 if out_i != 1 else 0.12, 0.42)
		out_sock.scale = Vector3(0.8, 0.8, 0.8)
		relay.add_child(out_sock)

	relay.direct_lights.append(light_pair["light"] as Light3D)
	relay.direct_emissives.append(light_pair["fixture"] as Node)
	electrical_root.add_child(relay)

	# Extra hub supplies near center
	var strip := POWER_STRIP_SCENE.instantiate() as Node3D
	strip.position = center + Vector3(0.8, 0.04, 0.8)
	electrical_root.add_child(strip)

	_spawn_cable(electrical_root, center + Vector3(-0.9, 0.15, 0.7), 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), 0.4)
	_spawn_cable(electrical_root, center + Vector3(0.2, 0.15, -0.5), 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), -0.6)
	_spawn_item(BATTERY_PICKUP_SCENE, props_root, center + Vector3(1.1, 0.15, -0.8), 0.2)
	_spawn_item(WALKIE_PICKUP_SCENE, props_root, center + Vector3(-1.1, 0.15, -0.9), -0.35)


func _dress_substation(
	room: Dictionary,
	cell_zone: Dictionary,
	door_edges: Dictionary,
	sector_nodes: Node3D,
	body: StaticBody3D,
	electrical_root: Node3D,
	props_root: Node3D,
	rng: RandomNumberGenerator
) -> void:
	var rect := room["rect"] as Rect2i
	var slots: Array[Dictionary] = _find_free_wall_slots(room, cell_zone, door_edges)
	_shuffle_dicts(slots, rng)

	var c_a := _cell_to_world(rect.position)
	var c_b := _cell_to_world(rect.end - Vector2i(1, 1))
	var center := (c_a + c_b) * 0.5
	var lp1: Dictionary = _create_ceiling_light_pair(sector_nodes, center.lerp(c_a, 0.45), Color("#E0F7FA"), 2.5, 13.0, false)
	var lp2: Dictionary = _create_ceiling_light_pair(sector_nodes, center.lerp(c_b, 0.45), Color("#E0F7FA"), 2.5, 13.0, false)

	var panel_xform := Transform3D(Basis.IDENTITY, center)
	if not slots.is_empty():
		var s0: Dictionary = slots[0]
		var w0: Vector3 = _cell_to_world(s0["cell"] as Vector2i)
		var d0 := s0["dir"] as Vector2i
		panel_xform = Transform3D(_wall_basis(d0), w0 + Vector3(float(d0.x), 0.0, float(d0.y)) * 1.38)

	_place_solid_prop(PROP_COMPUTER_SCENE, sector_nodes, body, panel_xform, Vector3(1.0, 2.0, 0.9), 1.0)

	var sub := PowerConsumer.new()
	sub.name = "Substation_%d" % int(room["id"])
	sub.consumer_name = sub.name
	sub.watt_draw = 650.0 + float(rng.randi_range(0, 2) * 50)
	sub.requires_fuse = true
	sub.switch_starts_on = true
	sub.transform = Transform3D(panel_xform.basis, panel_xform.origin + Vector3(0.0, 0.9, 0.0))

	var in_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
	in_sock.role = PowerSocket.Role.INPUT
	in_sock.socket_label = "sub_in"
	in_sock.position = Vector3(-0.32, 0.15, 0.52)
	in_sock.scale = Vector3(0.85, 0.85, 0.85)
	sub.add_child(in_sock)

	var fuse_sock := FUSE_SOCKET_SCENE.instantiate() as FuseSocket
	fuse_sock.position = Vector3(0.26, 0.15, 0.52)
	fuse_sock.scale = Vector3(0.85, 0.85, 0.85)
	sub.add_child(fuse_sock)

	var lever := INDUSTRIAL_LEVER_SCENE.instantiate() as IndustrialLever
	lever.is_on = true
	lever.position = Vector3(0.0, 0.42, 0.48)
	lever.scale = Vector3(0.75, 0.75, 0.75)
	sub.add_child(lever)

	# 2 downstream outputs for daisy-chaining deeper into the facility
	for out_i: int in range(2):
		var out_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
		out_sock.role = PowerSocket.Role.OUTPUT
		out_sock.socket_label = "sub_out_%d" % (out_i + 1)
		out_sock.position = Vector3(-0.22 + float(out_i) * 0.44, -0.25, 0.52)
		out_sock.scale = Vector3(0.82, 0.82, 0.82)
		sub.add_child(out_sock)

	sub.direct_lights.append(lp1["light"] as Light3D)
	sub.direct_lights.append(lp2["light"] as Light3D)
	sub.direct_emissives.append(lp1["fixture"] as Node)
	sub.direct_emissives.append(lp2["fixture"] as Node)
	electrical_root.add_child(sub)

	# Dressing + local cables + scavenging fuse
	for slot_idx: int in range(1, mini(slots.size(), 4)):
		var sl: Dictionary = slots[slot_idx]
		var w_pos: Vector3 = _cell_to_world(sl["cell"] as Vector2i)
		var dv := sl["dir"] as Vector2i
		var b := _wall_basis(dv)
		var p := w_pos + Vector3(float(dv.x), 0.0, float(dv.y)) * 1.35
		if slot_idx == 1:
			_place_solid_prop(PROP_CRATE_LONG_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(2.4, 0.77, 0.8), 0.385)
			_spawn_item(FUSE_PICKUP_SCENE, props_root, p + Vector3(0.0, 0.80, 0.0), rng.randf_range(0.0, TAU))
		elif slot_idx == 2:
			_place_solid_prop(PROP_VESSEL_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(1.1, 2.6, 1.1), 1.3)
		else:
			_place_solid_prop(PROP_AC_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(1.2, 1.1, 0.9), 0.55)

	_spawn_cable(electrical_root, center + Vector3(-0.7, 0.15, 0.4), 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), 0.2)
	_spawn_cable(electrical_root, center + Vector3(0.8, 0.15, -0.5), 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), -0.9)


func _dress_storage_or_flooded(
	room: Dictionary,
	is_flooded: bool,
	cell_zone: Dictionary,
	door_edges: Dictionary,
	sector_nodes: Node3D,
	body: StaticBody3D,
	electrical_root: Node3D,
	props_root: Node3D,
	rng: RandomNumberGenerator
) -> void:
	var rect := room["rect"] as Rect2i
	var c_a := _cell_to_world(rect.position)
	var c_b := _cell_to_world(rect.end - Vector2i(1, 1))
	var center := (c_a + c_b) * 0.5
	var slots: Array[Dictionary] = _find_free_wall_slots(room, cell_zone, door_edges)
	_shuffle_dicts(slots, rng)

	var light_col: Color = Color("#9BE7FF") if is_flooded else Color("#FFE0B2")
	var lp: Dictionary = _create_ceiling_light_pair(sector_nodes, center, light_col, 2.3, 12.0, false)

	for i: int in range(mini(slots.size(), 4)):
		var sl: Dictionary = slots[i]
		var w_pos := _cell_to_world(sl["cell"] as Vector2i)
		var dv := sl["dir"] as Vector2i
		var b := _wall_basis(dv)
		var p := w_pos + Vector3(float(dv.x), 0.0, float(dv.y)) * 1.38
		var roll: int = i % 3
		if roll == 0:
			_place_solid_prop(PROP_SHELF_TALL_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(1.9, 3.0, 0.8), 1.5)
		elif roll == 1:
			_place_solid_prop(PROP_CRATE_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(0.9, 0.85, 0.9), 0.42)
			var pickup_scene: PackedScene = FUSE_PICKUP_SCENE if rng.randf() < 0.55 else BATTERY_PICKUP_SCENE
			_spawn_item(pickup_scene, props_root, p + Vector3(0.0, 0.90, 0.0), rng.randf_range(0.0, TAU))
		else:
			_place_solid_prop(PROP_CHEST_SCENE, sector_nodes, body, Transform3D(b, p), Vector3(1.25, 0.65, 0.85), 0.32)

	# Auxiliary worklight consumer (high Watt draw when flipped ON)
	if not slots.is_empty():
		var sl0: Dictionary = slots[slots.size() - 1]
		var w0 := _cell_to_world(sl0["cell"] as Vector2i)
		var d0 := sl0["dir"] as Vector2i
		var aux_pos := w0 + Vector3(float(d0.x), 0.0, float(d0.y)) * 1.15
		var aux := PowerConsumer.new()
		aux.name = "AuxSector_%d" % int(room["id"])
		aux.consumer_name = aux.name
		aux.watt_draw = 850.0
		aux.requires_fuse = false
		aux.switch_starts_on = false
		aux.transform = Transform3D(_wall_basis(d0), aux_pos + Vector3(0.0, 0.85, 0.0))

		var in_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
		in_sock.role = PowerSocket.Role.INPUT
		in_sock.socket_label = "aux_in"
		in_sock.position = Vector3(-0.22, 0.0, 0.15)
		in_sock.scale = Vector3(0.82, 0.82, 0.82)
		aux.add_child(in_sock)

		var lever := INDUSTRIAL_LEVER_SCENE.instantiate() as IndustrialLever
		lever.is_on = false
		lever.position = Vector3(0.22, 0.0, 0.15)
		lever.scale = Vector3(0.8, 0.8, 0.8)
		aux.add_child(lever)

		aux.direct_lights.append(lp["light"] as Light3D)
		aux.direct_emissives.append(lp["fixture"] as Node)
		electrical_root.add_child(aux)

	if is_flooded:
		_spawn_puddle_and_damaged_cable(center, electrical_root, rng)
	else:
		var strip := POWER_STRIP_SCENE.instantiate() as Node3D
		strip.position = center + Vector3(0.5, 0.04, 0.3)
		electrical_root.add_child(strip)


func _dress_turbine_hall(
	room: Dictionary,
	cell_zone: Dictionary,
	door_edges: Dictionary,
	sector_nodes: Node3D,
	body: StaticBody3D,
	electrical_root: Node3D,
	props_root: Node3D,
	rng: RandomNumberGenerator
) -> void:
	var rect := room["rect"] as Rect2i
	var c_a := _cell_to_world(rect.position)
	var c_b := _cell_to_world(rect.end - Vector2i(1, 1))
	var center := (c_a + c_b) * 0.5

	# Hero Turbine Core + twin condensers at room center
	_place_solid_prop(PROP_POD_SCENE, sector_nodes, body, Transform3D(Basis.IDENTITY, center), Vector3(1.85, 3.6, 1.85), 1.8)
	_place_solid_prop(PROP_CAPSULE_SCENE, sector_nodes, body, Transform3D(Basis.IDENTITY, center + Vector3(-2.6, 0.0, 0.0)), Vector3(0.85, 1.65, 0.85), 0.82)
	_place_solid_prop(PROP_CAPSULE_SCENE, sector_nodes, body, Transform3D(Basis.IDENTITY, center + Vector3(2.6, 0.0, 0.0)), Vector3(0.85, 1.65, 0.85), 0.82)

	var lp1: Dictionary = _create_ceiling_light_pair(sector_nodes, center + Vector3(-2.2, 0.0, 2.2), Color("#FFB74D"), 2.8, 14.0, false)
	var lp2: Dictionary = _create_ceiling_light_pair(sector_nodes, center + Vector3(2.2, 0.0, -2.2), Color("#FFB74D"), 2.8, 14.0, false)

	var spot := SpotLight3D.new()
	spot.transform = Transform3D(Basis.from_euler(Vector3(-PI * 0.38, 0.0, 0.0)), center + Vector3(0.0, 3.7, 2.4))
	spot.light_color = Color("#FF9E40")
	spot.light_energy = 4.2
	spot.spot_range = 10.0
	spot.spot_angle = 44.0
	spot.visible = false
	sector_nodes.add_child(spot)

	var slots: Array[Dictionary] = _find_free_wall_slots(room, cell_zone, door_edges)
	_shuffle_dicts(slots, rng)
	var ctrl_xform := Transform3D(Basis.IDENTITY, center + Vector3(0.0, 0.0, 2.6))
	if not slots.is_empty():
		var sl0: Dictionary = slots[0]
		var w0 := _cell_to_world(sl0["cell"] as Vector2i)
		var d0 := sl0["dir"] as Vector2i
		ctrl_xform = Transform3D(_wall_basis(d0), w0 + Vector3(float(d0.x), 0.0, float(d0.y)) * 1.38)

	_place_solid_prop(PROP_COMPUTER_SCENE, sector_nodes, body, ctrl_xform, Vector3(1.0, 2.0, 0.9), 1.0)

	var turbine := PowerConsumer.new()
	turbine.name = "MainTurbine"
	turbine.consumer_name = "MainTurbine"
	turbine.watt_draw = 1100.0
	turbine.requires_fuse = true
	turbine.accepts_high_voltage = true
	turbine.switch_starts_on = false
	turbine.transform = Transform3D(ctrl_xform.basis, ctrl_xform.origin + Vector3(0.0, 0.95, 0.0))

	var in_sock := POWER_SOCKET_SCENE.instantiate() as PowerSocket
	in_sock.role = PowerSocket.Role.INPUT
	in_sock.socket_label = "turbine_in"
	in_sock.position = Vector3(-0.30, 0.15, 0.52)
	in_sock.scale = Vector3(0.85, 0.85, 0.85)
	turbine.add_child(in_sock)

	var fuse_sock := FUSE_SOCKET_SCENE.instantiate() as FuseSocket
	fuse_sock.position = Vector3(0.28, 0.15, 0.52)
	fuse_sock.scale = Vector3(0.85, 0.85, 0.85)
	turbine.add_child(fuse_sock)

	var lever := INDUSTRIAL_LEVER_SCENE.instantiate() as IndustrialLever
	lever.is_on = false
	lever.position = Vector3(0.0, 0.42, 0.48)
	lever.scale = Vector3(0.85, 0.85, 0.85)
	turbine.add_child(lever)

	turbine.direct_lights.append(lp1["light"] as Light3D)
	turbine.direct_lights.append(lp2["light"] as Light3D)
	turbine.direct_lights.append(spot)
	turbine.direct_emissives.append(lp1["fixture"] as Node)
	turbine.direct_emissives.append(lp2["fixture"] as Node)
	electrical_root.add_child(turbine)

	_spawn_item(FUSE_PICKUP_SCENE, props_root, center + Vector3(0.0, 0.25, 2.5), 0.3)
	_spawn_cable(electrical_root, center + Vector3(1.6, 0.15, 1.9), 15.5, false, Vector3(-0.5, 0.14, 0.0), Vector3(0.5, 0.14, 0.0), 0.8)


func _shuffle_dirs(arr: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _shuffle_vec2i(arr: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _shuffle_ints(arr: Array[int], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _shuffle_dicts(arr: Array[Dictionary], rng: RandomNumberGenerator) -> void:
	for i: int in range(arr.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp := arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
