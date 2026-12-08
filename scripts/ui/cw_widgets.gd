class_name CwWidgets
extends RefCounted

static var on_hover_sfx: Callable = Callable()
static var on_click_sfx: Callable = Callable()


class CwActionCard extends Control:
	signal pressed()

	var title_text: String = "AZIONE"
	var subtitle_text: String = ""
	var icon_id: StringName = &"play"
	var accent_color: Color = CwUITheme.HAZARD_YELLOW
	var primary_style: bool = false

	var _hovered: bool = false
	var _down: bool = false
	var _hover_anim: float = 0.0

	func _init(
		p_title: String = "AZIONE",
		p_subtitle: String = "",
		p_icon: StringName = &"play",
		p_accent: Color = CwUITheme.HAZARD_YELLOW,
		p_primary: bool = false
	) -> void:
		title_text = p_title
		subtitle_text = p_subtitle
		icon_id = p_icon
		accent_color = p_accent
		primary_style = p_primary
		custom_minimum_size = Vector2(390.0, 64.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(_on_enter)
		mouse_exited.connect(_on_exit)

	func _on_enter() -> void:
		_hovered = true
		if CwWidgets.on_hover_sfx.is_valid():
			CwWidgets.on_hover_sfx.call()

	func _on_exit() -> void:
		_hovered = false
		_down = false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_down = true
					queue_redraw()
				elif _down:
					_down = false
					if CwWidgets.on_click_sfx.is_valid():
						CwWidgets.on_click_sfx.call(false)
					pressed.emit()
					queue_redraw()
				accept_event()

	func _process(delta: float) -> void:
		var target: float = 1.0 if _hovered else 0.0
		if absf(_hover_anim - target) > 0.005:
			_hover_anim = lerpf(_hover_anim, target, clampf(16.0 * delta, 0.0, 1.0))
			queue_redraw()

	func _draw() -> void:
		var press_off := Vector2(2.5, 3.0) if _down else Vector2(0.0, 0.0)
		var hover_slide := Vector2(_hover_anim * 10.0, 0.0)
		var r := Rect2(Vector2(2.0, 2.0) + press_off + hover_slide, size - Vector2(18.0, 10.0))

		var fill: Color = accent_color if (primary_style or _hover_anim > 0.55) else CwUITheme.STEEL_PANEL
		var txt_col: Color = CwUITheme.INK_BLACK if (primary_style or _hover_anim > 0.55) else CwUITheme.PAPER_CREAM
		var sub_col: Color = CwUITheme.STEEL_DARK if (primary_style or _hover_anim > 0.55) else CwUITheme.TEXT_MUTED
		var sh_off := Vector2(2.0, 2.5) if _down else Vector2(5.0, 6.0)
		var strip_col: Color = CwUITheme.INK_BLACK if (primary_style or _hover_anim > 0.55) else accent_color

		CwUITheme.draw_chamfer_plate(self, r, fill, CwUITheme.INK_BLACK, 3.4, 12.0, sh_off, strip_col, true)

		var icon_center := r.position + Vector2(36.0, r.size.y * 0.5)
		CwUITheme.draw_vector_icon(
			self,
			icon_id,
			icon_center,
			15.0,
			CwUITheme.INK_BLACK if (primary_style or _hover_anim > 0.55) else accent_color,
			CwUITheme.PAPER_CREAM if (primary_style or _hover_anim > 0.55) else CwUITheme.INK_BLACK
		)

		var f_title: Font = CwUITheme.font_black()
		var f_sub: Font = CwUITheme.font_bold()
		var has_sub: bool = not subtitle_text.is_empty()
		var title_y: float = r.position.y + (r.size.y * 0.45 if has_sub else r.size.y * 0.62)
		draw_string(f_title, Vector2(r.position.x + 64.0, title_y), title_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 84.0, 20, txt_col)
		if has_sub:
			draw_string(f_sub, Vector2(r.position.x + 64.0, r.position.y + r.size.y * 0.76), subtitle_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 84.0, 12, sub_col)


class CwTabButton extends Control:
	signal selected()

	var label_text: String = "TAB"
	var is_active: bool = false:
		set(val):
			is_active = val
			queue_redraw()
	var _hovered: bool = false

	func _init(p_label: String = "TAB") -> void:
		label_text = p_label
		custom_minimum_size = Vector2(170.0, 44.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hovered = true
			if CwWidgets.on_hover_sfx.is_valid():
				CwWidgets.on_hover_sfx.call()
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				if CwWidgets.on_click_sfx.is_valid():
					CwWidgets.on_click_sfx.call(false)
				selected.emit()
				accept_event()

	func _draw() -> void:
		var r := Rect2(Vector2(2.0, 2.0), size - Vector2(8.0, 8.0))
		var fill: Color = CwUITheme.HAZARD_YELLOW if is_active else (CwUITheme.STEEL_LIGHT if _hovered else CwUITheme.STEEL_DARK)
		var txt_col: Color = CwUITheme.INK_BLACK if is_active else CwUITheme.PAPER_CREAM
		CwUITheme.draw_chamfer_plate(self, r, fill, CwUITheme.INK_BLACK, 3.0, 8.0, Vector2(3.0, 4.0), Color(0, 0, 0, 0), false)
		draw_string(CwUITheme.font_black(), Vector2(r.position.x + 12.0, r.position.y + r.size.y * 0.64), label_text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 24.0, 14, txt_col)


class CwBarSlider extends Control:
	signal value_changed(new_value: float)

	var label_text: String = "PARAMETRO"
	var min_val: float = 0.0
	var max_val: float = 1.0
	var step_val: float = 0.05
	var current_value: float = 0.5
	var unit_suffix: String = "%"
	var display_scale: float = 100.0
	var accent_color: Color = CwUITheme.HAZARD_YELLOW

	var _dragging: bool = false
	var _hovered: bool = false

	func _init(
		p_label: String = "PARAM",
		p_min: float = 0.0,
		p_max: float = 1.0,
		p_step: float = 0.05,
		p_val: float = 0.5,
		p_suffix: String = "%",
		p_disp_scale: float = 100.0,
		p_accent: Color = CwUITheme.HAZARD_YELLOW
	) -> void:
		label_text = p_label
		min_val = p_min
		max_val = p_max
		step_val = p_step
		current_value = p_val
		unit_suffix = p_suffix
		display_scale = p_disp_scale
		accent_color = p_accent
		custom_minimum_size = Vector2(480.0, 50.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func set_value_silent(v: float) -> void:
		current_value = clampf(v, min_val, max_val)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
				if mb.pressed:
					_update_from_mouse_x(mb.position.x, true)
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_update_from_mouse_x((event as InputEventMouseMotion).position.x, false)
			accept_event()

	func _update_from_mouse_x(mx: float, play_sfx: bool) -> void:
		var bar_x0: float = 215.0
		var bar_x1: float = maxf(size.x - 95.0, bar_x0 + 40.0)
		var ratio: float = clampf((mx - bar_x0) / (bar_x1 - bar_x0), 0.0, 1.0)
		var raw: float = lerpf(min_val, max_val, ratio)
		if step_val > 0.0001:
			raw = snappedf(raw, step_val)
		raw = clampf(raw, min_val, max_val)
		if not is_equal_approx(raw, current_value):
			current_value = raw
			if play_sfx and CwWidgets.on_click_sfx.is_valid():
				CwWidgets.on_click_sfx.call(false)
			value_changed.emit(current_value)
			queue_redraw()

	func _draw() -> void:
		var bg := Rect2(Vector2.ZERO, size - Vector2(4.0, 4.0))
		CwUITheme.draw_chamfer_plate(self, bg, CwUITheme.STEEL_LIGHT if _hovered else CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 2.5, 8.0, Vector2(3.0, 3.0), Color(0, 0, 0, 0), false)
		draw_string(CwUITheme.font_bold(), Vector2(16.0, size.y * 0.56), label_text, HORIZONTAL_ALIGNMENT_LEFT, 192.0, 14, CwUITheme.PAPER_CREAM)

		var seg_count: int = 14
		var bar_x0: float = 215.0
		var bar_w: float = maxf(size.x - 310.0, 120.0)
		var gap: float = 4.0
		var seg_w: float = (bar_w - gap * float(seg_count - 1)) / float(seg_count)
		var norm: float = clampf((current_value - min_val) / maxf(max_val - min_val, 0.001), 0.0, 1.0)
		var active_segs: int = roundi(norm * float(seg_count))

		for i: int in range(seg_count):
			var sx: float = bar_x0 + float(i) * (seg_w + gap)
			var pts := PackedVector2Array([
				Vector2(sx + 3.0, 12.0),
				Vector2(sx + seg_w + 3.0, 12.0),
				Vector2(sx + seg_w, size.y - 16.0),
				Vector2(sx, size.y - 16.0),
			])
			var lit: bool = i < active_segs
			draw_colored_polygon(pts, accent_color if lit else CwUITheme.STEEL_PANEL)
			var c_pts := pts.duplicate()
			c_pts.append(pts[0])
			draw_polyline(c_pts, CwUITheme.INK_BLACK, 2.0, true)

		var disp_val: float = current_value * display_scale
		var val_str: String = ("%.1f%s" % [disp_val, unit_suffix]) if (absf(display_scale - 1.0) < 0.05 and step_val < 0.5) else ("%d%s" % [roundi(disp_val), unit_suffix])
		draw_string(CwUITheme.font_mono(), Vector2(bar_x0 + bar_w + 14.0, size.y * 0.58), val_str, HORIZONTAL_ALIGNMENT_LEFT, 76.0, 15, accent_color)


class CwToggleSwitch extends Control:
	signal toggled(active: bool)

	var label_text: String = "OPZIONE"
	var is_on: bool = false
	var on_text: String = "ATTIVO"
	var off_text: String = "SPENTO"
	var _hovered: bool = false

	func _init(
		p_label: String = "OPZIONE",
		p_on: bool = false,
		p_on_txt: String = "ATTIVO",
		p_off_txt: String = "SPENTO"
	) -> void:
		label_text = p_label
		is_on = p_on
		on_text = p_on_txt
		off_text = p_off_txt
		custom_minimum_size = Vector2(480.0, 48.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hovered = true
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			queue_redraw()
		)

	func set_state_silent(active: bool) -> void:
		is_on = active
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				is_on = not is_on
				if CwWidgets.on_click_sfx.is_valid():
					CwWidgets.on_click_sfx.call(not is_on)
				toggled.emit(is_on)
				queue_redraw()
				accept_event()

	func _draw() -> void:
		var bg := Rect2(Vector2.ZERO, size - Vector2(4.0, 4.0))
		CwUITheme.draw_chamfer_plate(self, bg, CwUITheme.STEEL_LIGHT if _hovered else CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 2.5, 8.0, Vector2(3.0, 3.0), Color(0, 0, 0, 0), false)
		draw_string(CwUITheme.font_bold(), Vector2(16.0, size.y * 0.57), label_text, HORIZONTAL_ALIGNMENT_LEFT, 280.0, 14, CwUITheme.PAPER_CREAM)

		var sw_rect := Rect2(size.x - 148.0, 8.0, 130.0, size.y - 20.0)
		var fill: Color = CwUITheme.VISOR_GREEN if is_on else CwUITheme.STEEL_PANEL
		CwUITheme.draw_chamfer_plate(self, sw_rect, fill, CwUITheme.INK_BLACK, 2.5, 6.0, Vector2(2.0, 2.0), Color(0, 0, 0, 0), false)
		var txt: String = on_text if is_on else off_text
		var t_col: Color = CwUITheme.INK_BLACK if is_on else CwUITheme.TEXT_MUTED
		draw_string(CwUITheme.font_black(), Vector2(sw_rect.position.x + 12.0, sw_rect.position.y + sw_rect.size.y * 0.66), txt, HORIZONTAL_ALIGNMENT_CENTER, sw_rect.size.x - 24.0, 13, t_col)


class CwSuitPicker extends Control:
	signal suit_selected(slot_idx: int)

	const SUIT_NAMES: PackedStringArray = ["GIALLO", "ARANCIONE", "AZZURRO", "ROSSO"]
	var selected_slot: int = 0

	func _init() -> void:
		custom_minimum_size = Vector2(336.0, 88.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

	func set_selected_silent(idx: int) -> void:
		selected_slot = clampi(idx, 0, 3)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				var slot_w: float = (size.x - 18.0) / 4.0
				var idx: int = clampi(int(mb.position.x / maxf(slot_w, 1.0)), 0, 3)
				if idx != selected_slot:
					selected_slot = idx
					if CwWidgets.on_click_sfx.is_valid():
						CwWidgets.on_click_sfx.call(false)
					suit_selected.emit(selected_slot)
					queue_redraw()
				accept_event()

	func _draw() -> void:
		var slot_w: float = (size.x - 24.0) / 4.0
		for i: int in range(4):
			var col: Color = PlayerController.CREW_COLORS[i]
			var x: float = float(i) * (slot_w + 6.0)
			var is_sel: bool = (i == selected_slot)
			var r := Rect2(Vector2(x, 0.0 if is_sel else 6.0), Vector2(slot_w, size.y - (6.0 if is_sel else 12.0)))
			CwUITheme.draw_chamfer_plate(
				self,
				r,
				CwUITheme.STEEL_LIGHT if is_sel else CwUITheme.STEEL_DARK,
				CwUITheme.HAZARD_YELLOW if is_sel else CwUITheme.INK_BLACK,
				3.4 if is_sel else 2.4,
				8.0,
				Vector2(3.0, 4.0),
				Color(0, 0, 0, 0),
				false
			)
			CwUITheme.draw_vector_icon(self, &"helmet", r.position + Vector2(r.size.x * 0.5, r.size.y * 0.42), 18.0, col, CwUITheme.INK_BLACK)
			draw_string(CwUITheme.font_mono(), Vector2(r.position.x + 4.0, r.end.y - 9.0), SUIT_NAMES[i], HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 8.0, 10, CwUITheme.PAPER_CREAM if is_sel else CwUITheme.TEXT_MUTED)


class CwMiniButton extends Control:
	signal pressed()

	var label_text: String = "OK"
	var accent_color: Color = CwUITheme.HAZARD_YELLOW
	var solid_fill: bool = true
	var is_selected: bool = false:
		set(val):
			is_selected = val
			queue_redraw()
	var font_size: int = 14

	var _hovered: bool = false
	var _down: bool = false

	func _init(
		p_label: String = "OK",
		p_accent: Color = CwUITheme.HAZARD_YELLOW,
		p_solid: bool = true,
		p_min_size: Vector2 = Vector2(140.0, 46.0),
		p_font_size: int = 14
	) -> void:
		label_text = p_label
		accent_color = p_accent
		solid_fill = p_solid
		font_size = p_font_size
		custom_minimum_size = p_min_size
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hovered = true
			if CwWidgets.on_hover_sfx.is_valid():
				CwWidgets.on_hover_sfx.call()
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			_down = false
			queue_redraw()
		)

	func set_appearance(p_label: String, p_accent: Color, p_solid: bool = true) -> void:
		label_text = p_label
		accent_color = p_accent
		solid_fill = p_solid
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_down = true
					queue_redraw()
				elif _down:
					_down = false
					if CwWidgets.on_click_sfx.is_valid():
						CwWidgets.on_click_sfx.call(false)
					pressed.emit()
					queue_redraw()
				accept_event()

	func _draw() -> void:
		var press_off := Vector2(2.0, 2.5) if _down else Vector2.ZERO
		var r := Rect2(Vector2(1.0, 1.0) + press_off, size - Vector2(6.0, 7.0))
		var highlighted: bool = solid_fill or is_selected or _hovered
		var fill: Color = accent_color.lightened(0.08 if _hovered and solid_fill else 0.0) if highlighted else CwUITheme.STEEL_PANEL
		var txt_col: Color = CwUITheme.INK_BLACK if highlighted else CwUITheme.PAPER_CREAM
		var sh_off := Vector2(1.5, 2.0) if _down else Vector2(3.5, 4.5)
		var border_col: Color = CwUITheme.INK_BLACK
		CwUITheme.draw_chamfer_plate(self, r, fill, border_col, 2.8, 8.0, sh_off, Color(0, 0, 0, 0), false)
		var baseline_y: float = r.position.y + r.size.y * 0.5 + float(font_size) * 0.36
		draw_string(CwUITheme.font_black(), Vector2(r.position.x + 8.0, baseline_y), label_text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x - 16.0, font_size, txt_col)


class CwLanLobbyCard extends Control:
	signal join_clicked(ip: String, port: int, room_code: String)

	var lobby_name: String = "STANZA"
	var lobby_ip: String = ""
	var lobby_port: int = 7777
	var lobby_room_code: String = ""
	var player_count: int = 1
	var max_players: int = 4
	var round_num: int = 1

	var _hovered: bool = false
	var _down: bool = false

	func _init(info: Dictionary = {}) -> void:
		lobby_name = String(info.get("host_name", "SQUADRA"))
		lobby_ip = String(info.get("ip", "127.0.0.1"))
		lobby_port = int(info.get("port", 7777))
		lobby_room_code = String(info.get("room_code", ""))
		player_count = int(info.get("players", 1))
		max_players = int(info.get("max_players", 4))
		round_num = int(info.get("round", 1))
		custom_minimum_size = Vector2(630.0, 48.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func() -> void:
			_hovered = true
			if CwWidgets.on_hover_sfx.is_valid():
				CwWidgets.on_hover_sfx.call()
			queue_redraw()
		)
		mouse_exited.connect(func() -> void:
			_hovered = false
			_down = false
			queue_redraw()
		)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_down = true
					queue_redraw()
				elif _down:
					_down = false
					if CwWidgets.on_click_sfx.is_valid():
						CwWidgets.on_click_sfx.call(false)
					join_clicked.emit(lobby_ip, lobby_port, lobby_room_code)
					queue_redraw()
				accept_event()

	func _draw() -> void:
		var press_off := Vector2(2.0, 2.0) if _down else Vector2.ZERO
		var r := Rect2(Vector2(1.0, 1.0) + press_off, size - Vector2(6.0, 6.0))
		var fill: Color = CwUITheme.STEEL_LIGHT if _hovered else CwUITheme.STEEL_PANEL
		CwUITheme.draw_chamfer_plate(self, r, fill, CwUITheme.VISOR_GREEN if _hovered else CwUITheme.INK_BLACK, 2.6, 8.0, Vector2(3.0, 3.0), CwUITheme.VISOR_GREEN, false)
		draw_circle(Vector2(r.position.x + 24.0, r.position.y + r.size.y * 0.5), 5.5, CwUITheme.VISOR_GREEN)
		draw_string(CwUITheme.font_black(), Vector2(r.position.x + 38.0, r.position.y + 20.0), "STANZA DI %s" % lobby_name, HORIZONTAL_ALIGNMENT_LEFT, 320.0, 14, CwUITheme.PAPER_CREAM)
		var sub_addr: String = ("%s (%s)" % [lobby_room_code, lobby_ip]) if not lobby_room_code.is_empty() else lobby_ip
		draw_string(CwUITheme.font_mono(), Vector2(r.position.x + 38.0, r.position.y + 36.0), "%s · TURNO #%02d · %d/%d GIOCATORI" % [sub_addr, round_num, player_count, max_players], HORIZONTAL_ALIGNMENT_LEFT, 420.0, 11, CwUITheme.TEXT_MUTED)
		var pill := Rect2(r.end.x - 108.0, r.position.y + 8.0, 96.0, r.size.y - 16.0)
		CwUITheme.draw_chamfer_plate(self, pill, CwUITheme.VISOR_GREEN, CwUITheme.INK_BLACK, 2.2, 6.0, Vector2(2.0, 2.0), Color(0, 0, 0, 0), false)
		draw_string(CwUITheme.font_black(), Vector2(pill.position.x + 6.0, pill.position.y + pill.size.y * 0.67), "ENTRA", HORIZONTAL_ALIGNMENT_CENTER, pill.size.x - 12.0, 13, CwUITheme.INK_BLACK)
