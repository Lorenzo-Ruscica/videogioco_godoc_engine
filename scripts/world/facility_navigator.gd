class_name FacilityNavigator
extends NavigationRegion3D

const CELL_SIZE: float = 4.0
const HALF_QUAD: float = 1.30
const DIRS_CARDINAL: Array[Vector2i] = [
	Vector2i(0, -1),
	Vector2i(1, 0),
	Vector2i(0, 1),
	Vector2i(-1, 0),
]

var _cell_zone: Dictionary = {}
var _door_edges: Dictionary = {}
var _blocked_cells: Dictionary = {}
var _neighbors: Dictionary = {}


func _ready() -> void:
	add_to_group("facility_navigator")


func _edge_key(a: Vector2i, b: Vector2i) -> String:
	if a.x < b.x or (a.x == b.x and a.y < b.y):
		return "%d,%d|%d,%d" % [a.x, a.y, b.x, b.y]
	return "%d,%d|%d,%d" % [b.x, b.y, a.x, a.y]


func world_to_cell(pos: Vector3) -> Vector2i:
	return Vector2i(int(round(pos.x / CELL_SIZE)), int(round(pos.z / CELL_SIZE)))


func cell_to_world(cell: Vector2i, y_height: float = 0.05) -> Vector3:
	return Vector3(float(cell.x) * CELL_SIZE, y_height, float(cell.y) * CELL_SIZE)


func is_walkable_cell(cell: Vector2i) -> bool:
	return _cell_zone.has(cell)


func rebuild_from_layout(layout: Dictionary) -> Dictionary:
	_cell_zone = (layout.get("cell_zone", {}) as Dictionary).duplicate()
	_door_edges = (layout.get("door_edges", {}) as Dictionary).duplicate()
	_blocked_cells = (layout.get("blocked_nav_cells", {}) as Dictionary).duplicate()
	_neighbors.clear()

	var vertices := PackedVector3Array()
	var cell_corners: Dictionary = {}
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 0.35
	nav_mesh.agent_height = 2.0

	for cell_var: Variant in _cell_zone.keys():
		var c := cell_var as Vector2i
		if _blocked_cells.has(c):
			continue
		var wx: float = float(c.x) * CELL_SIZE
		var wz: float = float(c.y) * CELL_SIZE
		var base_idx: int = vertices.size()
		# nw=0, ne=1, se=2, sw=3
		vertices.append(Vector3(wx - HALF_QUAD, 0.04, wz - HALF_QUAD))
		vertices.append(Vector3(wx + HALF_QUAD, 0.04, wz - HALF_QUAD))
		vertices.append(Vector3(wx + HALF_QUAD, 0.04, wz + HALF_QUAD))
		vertices.append(Vector3(wx - HALF_QUAD, 0.04, wz + HALF_QUAD))
		cell_corners[c] = base_idx

		var adj: Array[Vector2i] = []
		var zone_a: int = int(_cell_zone[c])
		for d: Vector2i in DIRS_CARDINAL:
			var nb := c + d
			if not _cell_zone.has(nb) or _blocked_cells.has(nb):
				continue
			var zone_b: int = int(_cell_zone[nb])
			if zone_a == zone_b or _door_edges.has(_edge_key(c, nb)):
				adj.append(nb)
		_neighbors[c] = adj

	nav_mesh.set_vertices(vertices)
	nav_mesh.clear_polygons()

	for cell_var: Variant in _cell_zone.keys():
		var c := cell_var as Vector2i
		if _blocked_cells.has(c):
			continue
		var b_idx: int = int(cell_corners[c])
		var nw: int = b_idx + 0
		var ne: int = b_idx + 1
		var se: int = b_idx + 2
		var sw: int = b_idx + 3
		nav_mesh.add_polygon(PackedInt32Array([nw, sw, se, ne]))

		var adj_list := _neighbors[c] as Array[Vector2i]
		var east := c + Vector2i(1, 0)
		if adj_list.has(east):
			var nb_idx: int = int(cell_corners[east])
			var nb_nw: int = nb_idx + 0
			var nb_sw: int = nb_idx + 3
			nav_mesh.add_polygon(PackedInt32Array([ne, se, nb_sw, nb_nw]))

		var south := c + Vector2i(0, 1)
		if adj_list.has(south):
			var nb_idx2: int = int(cell_corners[south])
			var nb_nw2: int = nb_idx2 + 0
			var nb_ne2: int = nb_idx2 + 1
			nav_mesh.add_polygon(PackedInt32Array([sw, nb_nw2, nb_ne2, se]))

	navigation_mesh = nav_mesh
	return {
		"cells": _cell_zone.size(),
		"polygons": nav_mesh.get_polygon_count(),
	}


func _nearest_valid_cell(target_cell: Vector2i) -> Vector2i:
	if _cell_zone.has(target_cell) and not _blocked_cells.has(target_cell):
		return target_cell
	var best_cell := target_cell
	var best_d2: int = 99999999
	for cell_var: Variant in _cell_zone.keys():
		var c := cell_var as Vector2i
		if _blocked_cells.has(c):
			continue
		var dx: int = c.x - target_cell.x
		var dy: int = c.y - target_cell.y
		var d2: int = dx * dx + dy * dy
		if d2 < best_d2:
			best_d2 = d2
			best_cell = c
	return best_cell


func find_world_path(
	from_pos: Vector3,
	to_pos: Vector3,
	light_sys: LightSystem = null,
	avoid_lit: bool = false
) -> PackedVector3Array:
	var result := PackedVector3Array()
	if _cell_zone.is_empty():
		return result

	var start_cell: Vector2i = _nearest_valid_cell(world_to_cell(from_pos))
	var goal_cell: Vector2i = _nearest_valid_cell(world_to_cell(to_pos))
	if start_cell == goal_cell:
		result.append(Vector3(to_pos.x, 0.05, to_pos.z))
		return result

	var open_set: Array[Vector2i] = [start_cell]
	var came_from: Dictionary = {}
	var g_score: Dictionary = {start_cell: 0.0}
	var f_score: Dictionary = {start_cell: _heuristic(start_cell, goal_cell)}
	var closed: Dictionary = {}

	while not open_set.is_empty():
		var best_idx: int = 0
		var best_f: float = float(f_score.get(open_set[0], 999999.0))
		for i: int in range(1, open_set.size()):
			var fi: float = float(f_score.get(open_set[i], 999999.0))
			if fi < best_f:
				best_f = fi
				best_idx = i

		var current: Vector2i = open_set[best_idx]
		open_set.remove_at(best_idx)
		if current == goal_cell:
			return _reconstruct_world_path(came_from, current, to_pos)

		closed[current] = true
		var adj := _neighbors.get(current, []) as Array[Vector2i]
		for nb: Vector2i in adj:
			if closed.has(nb):
				continue
			var step_cost: float = 1.0
			if avoid_lit and is_instance_valid(light_sys):
				var probe: Vector3 = cell_to_world(nb, 1.0)
				if not light_sys.is_in_zero_darkness(probe, 0.03):
					step_cost = 42.0
			var tentative_g: float = float(g_score.get(current, 999999.0)) + step_cost
			if tentative_g < float(g_score.get(nb, 999999.0)):
				came_from[nb] = current
				g_score[nb] = tentative_g
				f_score[nb] = tentative_g + _heuristic(nb, goal_cell)
				if not open_set.has(nb):
					open_set.append(nb)

	return result


func _heuristic(a: Vector2i, b: Vector2i) -> float:
	return float(absi(a.x - b.x) + absi(a.y - b.y))


func _reconstruct_world_path(came_from: Dictionary, end_cell: Vector2i, exact_end: Vector3) -> PackedVector3Array:
	var cell_chain: Array[Vector2i] = [end_cell]
	var cur := end_cell
	while came_from.has(cur):
		cur = came_from[cur] as Vector2i
		cell_chain.push_front(cur)

	var pts := PackedVector3Array()
	for i: int in range(cell_chain.size()):
		var c: Vector2i = cell_chain[i]
		if i > 0:
			var prev: Vector2i = cell_chain[i - 1]
			var portal := (cell_to_world(prev, 0.05) + cell_to_world(c, 0.05)) * 0.5
			pts.append(portal)
		if i < cell_chain.size() - 1:
			pts.append(cell_to_world(c, 0.05))
	pts.append(Vector3(exact_end.x, 0.05, exact_end.z))
	return pts


func pick_dark_cells(
	light_sys: LightSystem,
	min_dist_from: Vector3,
	min_dist: float,
	rng: RandomNumberGenerator
) -> Array[Vector3]:
	var candidates: Array[Vector3] = []
	for cell_var: Variant in _cell_zone.keys():
		var c := cell_var as Vector2i
		if _blocked_cells.has(c):
			continue
		var z_id: int = int(_cell_zone[c])
		if z_id == 2:
			continue
		var pos: Vector3 = cell_to_world(c, 0.06)
		if pos.distance_to(min_dist_from) < min_dist:
			continue
		if is_instance_valid(light_sys) and not light_sys.is_in_zero_darkness(pos + Vector3(0.0, 1.0, 0.0), 0.02):
			continue
		candidates.append(pos)

	for i: int in range(candidates.size() - 1, 0, -1):
		var j: int = rng.randi_range(0, i)
		var tmp: Vector3 = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp
	return candidates
