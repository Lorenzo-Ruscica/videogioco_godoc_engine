class_name GameHUD
extends Control

var _main_scene: Node = null
var _players_root: Node = null
var _game_loop: GameLoopManager = null
var _network_manager: NetworkManager = null

var _clock: float = 0.0
var _banner_text: String = ""
var _banner_sub: String = ""
var _banner_color: Color = CwUITheme.HAZARD_YELLOW
var _banner_timer: float = 0.0
var _banner_total: float = 2.8


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func configure(
	main_scene: Node,
	players_root: Node,
	game_loop: GameLoopManager,
	network_manager: NetworkManager
) -> void:
	_main_scene = main_scene
	_players_root = players_root
	_game_loop = game_loop
	_network_manager = network_manager

	if is_instance_valid(_game_loop):
		if not _game_loop.extraction_started.is_connected(_on_extraction_started):
			_game_loop.extraction_started.connect(_on_extraction_started)
		if not _game_loop.extraction_completed.is_connected(_on_extraction_completed):
			_game_loop.extraction_completed.connect(_on_extraction_completed)
	if is_instance_valid(_players_root):
		for ch: Node in _players_root.get_children():
			if ch is PlayerController:
				var pc := ch as PlayerController
				if not pc.solo_defib_triggered.is_connected(_on_solo_defib_triggered):
					pc.solo_defib_triggered.connect(_on_solo_defib_triggered)


func _on_solo_defib_triggered(remaining: int) -> void:
	show_event_banner("AUTODEFIBRILLATORE D'EMERGENZA ATTIVATO!", "RIAVVIO VITALE RIUSCITO · CARICHE RESIDUE: %d" % remaining, CwUITheme.RADIO_CYAN, 3.2)


func show_event_banner(title: String, subtitle: String, color: Color = CwUITheme.HAZARD_YELLOW, duration: float = 2.8) -> void:
	_banner_text = title
	_banner_sub = subtitle
	_banner_color = color
	_banner_total = maxf(duration, 0.5)
	_banner_timer = _banner_total


func _on_extraction_started(_dur: float) -> void:
	show_event_banner("TURBINA ONLINE — FRENESIA ATTIVA!", "RIENTRA SULLA PEDANA DI ESTRAZIONE NELLO SPAWNBAY", CwUITheme.ALERT_RED, 3.4)


func _on_extraction_completed(victory: bool, total_ext: int) -> void:
	if victory:
		show_event_banner("ESTRAZIONE COMPLETATA! (QUOTA %d)" % total_ext, "GENERAZIONE PROSSIMO SETTORE INDUSTRIALE...", CwUITheme.VISOR_GREEN, 2.4)
	else:
		show_event_banner("TURNO FALLITO — BLACKOUT TOTALE", "SQUADRA ELIMINATA · RIAVVIO IMPIANTO", CwUITheme.ALERT_RED, 3.0)


func _process(delta: float) -> void:
	if not visible:
		return
	_clock += delta
	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - delta)
	queue_redraw()


func _draw() -> void:
	if size.x < 100.0 or size.y < 100.0:
		return
	var local_pc: PlayerController = _get_local_player()
	_draw_top_mission_header()
	_draw_crew_roster()
	if is_instance_valid(local_pc):
		_draw_biometrics_panel(local_pc)
		_draw_held_item_panel(local_pc)
		if not local_pc.ui_input_blocked:
			_draw_reticle_and_prompt(local_pc)
	if _banner_timer > 0.0:
		_draw_event_banner()


func _draw_top_mission_header() -> void:
	var round_num: int = int(_main_scene.get("current_round")) if is_instance_valid(_main_scene) else 1
	var phase: int = int(_game_loop.current_phase) if is_instance_valid(_game_loop) else 0
	var ext_count: int = _game_loop.completed_extractions if is_instance_valid(_game_loop) else 0
	var time_rem: float = _game_loop.time_remaining_sec if is_instance_valid(_game_loop) else 0.0

	var gen_watts: float = 0.0
	var gen_max: float = 2400.0
	var gen_blackout: bool = false
	if is_inside_tree() and get_tree() != null:
		var g: Node = get_tree().get_first_node_in_group("power_generators")
		if g is PowerGenerator:
			var pg := g as PowerGenerator
			gen_watts = pg.current_watts
			gen_max = maxf(pg.max_watts, 1.0)
			gen_blackout = not pg.breaker_closed

	if phase == GameLoopManager.Phase.EXTRACTION_COUNTDOWN:
		var w: float = 440.0
		var h: float = 82.0
		var r := Rect2((size.x - w) * 0.5, 14.0, w, h)
		var pulse_red: bool = time_rem < 20.0 and sin(_clock * 14.0) > 0.0
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_DARK, CwUITheme.ALERT_RED if pulse_red else CwUITheme.INK_BLACK, 3.4, 12.0, Vector2(5.0, 6.0), Color(0, 0, 0, 0), true)
		CwUITheme.draw_hazard_bar(self, Rect2(r.position.x + 14.0, r.position.y + 6.0, w - 28.0, 9.0), CwUITheme.ALERT_RED, CwUITheme.INK_BLACK, 12.0)

		var mins: int = int(floor(time_rem / 60.0))
		var secs: float = fmod(time_rem, 60.0)
		var t_str := "%02d:%05.2f" % [mins, secs]
		draw_string(CwUITheme.font_black(), Vector2(r.position.x + 20.0, r.position.y + 42.0), "ESTRAZIONE!", HORIZONTAL_ALIGNMENT_LEFT, 210.0, 20, CwUITheme.ALERT_RED if pulse_red else CwUITheme.HAZARD_YELLOW)
		draw_string(CwUITheme.font_mono(), Vector2(r.end.x - 165.0, r.position.y + 45.0), t_str, HORIZONTAL_ALIGNMENT_RIGHT, 145.0, 26, CwUITheme.PAPER_CREAM)

		var pad_ratio: float = 0.0
		if is_instance_valid(_game_loop) and _game_loop.pad_extract_hold_sec > 0.0:
			pad_ratio = clampf(_game_loop._pad_hold_elapsed / _game_loop.pad_extract_hold_sec, 0.0, 1.0)
		var sub_txt: String = "TIENI LA PEDANA: %d%%" % roundi(pad_ratio * 100.0) if pad_ratio > 0.02 else "TORNA NELLO SPAWNBAY (FRENESIA ATTIVA)"
		draw_string(CwUITheme.font_bold(), Vector2(r.position.x + 20.0, r.position.y + 68.0), sub_txt, HORIZONTAL_ALIGNMENT_CENTER, w - 40.0, 12, CwUITheme.VISOR_GREEN if pad_ratio > 0.02 else CwUITheme.TEXT_MUTED)
	else:
		var w: float = 410.0
		var h: float = 64.0
		var r := Rect2((size.x - w) * 0.5, 14.0, w, h)
		var accent: Color = CwUITheme.ALERT_RED if gen_blackout else CwUITheme.HAZARD_YELLOW
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.0, 10.0, Vector2(4.0, 5.0), accent, false)

		draw_string(CwUITheme.font_black(), Vector2(r.position.x + 20.0, r.position.y + 27.0), "TURNO #%02d" % round_num, HORIZONTAL_ALIGNMENT_LEFT, 140.0, 16, CwUITheme.PAPER_CREAM)

		# 5 shift quota diamonds
		for i: int in range(5):
			var d_cx: float = r.position.x + 150.0 + float(i) * 18.0
			var d_cy: float = r.position.y + 21.0
			var pts := PackedVector2Array([Vector2(d_cx, d_cy - 6.0), Vector2(d_cx + 6.0, d_cy), Vector2(d_cx, d_cy + 6.0), Vector2(d_cx - 6.0, d_cy)])
			draw_colored_polygon(pts, CwUITheme.VISOR_GREEN if i < ext_count else CwUITheme.STEEL_LIGHT)
			var cl := pts.duplicate()
			cl.append(pts[0])
			draw_polyline(cl, CwUITheme.INK_BLACK, 1.8, true)

		var watt_col: Color = CwUITheme.ALERT_RED if gen_blackout else (CwUITheme.SAFETY_ORANGE if gen_watts >= gen_max * 0.8 else CwUITheme.VISOR_GREEN)
		var watt_str: String = "BLACKOUT!" if gen_blackout else "%d/%dW" % [roundi(gen_watts), roundi(gen_max)]
		draw_string(CwUITheme.font_mono(), Vector2(r.end.x - 135.0, r.position.y + 27.0), watt_str, HORIZONTAL_ALIGNMENT_RIGHT, 120.0, 14, watt_col)

		var obj_txt: String = "STABILIZZAZIONE TURBINA IN CORSO..." if phase == GameLoopManager.Phase.TURBINE_STABILIZING else "OBIETTIVO: ALIMENTA LA TURBINA PRINCIPALE"
		draw_string(CwUITheme.font_bold(), Vector2(r.position.x + 20.0, r.position.y + 50.0), obj_txt, HORIZONTAL_ALIGNMENT_LEFT, w - 34.0, 12, CwUITheme.HAZARD_YELLOW if phase == GameLoopManager.Phase.TURBINE_STABILIZING else CwUITheme.TEXT_MUTED)


func _draw_crew_roster() -> void:
	if not is_instance_valid(_players_root):
		return
	var crew: Array[PlayerController] = []
	for ch: Node in _players_root.get_children():
		if ch is PlayerController:
			crew.append(ch as PlayerController)
	if crew.is_empty():
		return

	var card_w: float = 178.0
	var card_h: float = 34.0
	var start_x: float = size.x - card_w - 18.0
	var cur_y: float = 14.0

	for pc: PlayerController in crew:
		var r := Rect2(start_x, cur_y, card_w, card_h)
		var is_loc: bool = pc.is_local_player
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_PANEL if is_loc else CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 2.5, 7.0, Vector2(3.0, 4.0), pc.suit_color, false)
		CwUITheme.draw_vector_icon(self, &"helmet", Vector2(r.position.x + 24.0, r.position.y + card_h * 0.5), 10.0, pc.suit_color, CwUITheme.INK_BLACK)

		var tag: String = "TU" if is_loc else "COMPAGNO %d" % (pc.player_slot + 1)
		var st_str: String = "OK"
		var st_col: Color = CwUITheme.VISOR_GREEN
		match pc.current_state:
			PlayerController.State.RAGDOLL_STUN:
				st_str = "SCOSSA"
				st_col = CwUITheme.RADIO_CYAN
			PlayerController.State.DOWNED:
				st_str = "A TERRA"
				st_col = CwUITheme.ALERT_RED
			PlayerController.State.ELIMINATED:
				st_str = "K.O."
				st_col = CwUITheme.TEXT_MUTED

		draw_string(CwUITheme.font_bold(), Vector2(r.position.x + 40.0, r.position.y + 22.0), tag, HORIZONTAL_ALIGNMENT_LEFT, 82.0, 11, CwUITheme.PAPER_CREAM)
		if pc.voice_level > 0.08:
			draw_circle(Vector2(r.end.x - 56.0, r.position.y + 17.0), 4.0 + pc.voice_level * 2.5, CwUITheme.VISOR_GREEN)
		draw_string(CwUITheme.font_mono(), Vector2(r.end.x - 52.0, r.position.y + 22.0), st_str, HORIZONTAL_ALIGNMENT_RIGHT, 44.0, 10, st_col)
		cur_y += card_h + 6.0


func _draw_biometrics_panel(pc: PlayerController) -> void:
	var w: float = 294.0
	var h: float = 104.0
	var r := Rect2(18.0, size.y - h - 18.0, w, h)

	var status_txt: String = "OPERATIVO"
	var status_col: Color = CwUITheme.VISOR_GREEN
	match pc.current_state:
		PlayerController.State.RAGDOLL_STUN:
			status_txt = "SCOSSA ELETTRICA!"
			status_col = CwUITheme.RADIO_CYAN
		PlayerController.State.DOWNED:
			status_txt = "A TERRA (%.0fs)" % pc.get_revive_remaining_sec()
			status_col = CwUITheme.ALERT_RED
		PlayerController.State.ELIMINATED:
			status_txt = "FUORI TURNO"
			status_col = CwUITheme.TEXT_MUTED

	CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.2, 12.0, Vector2(5.0, 6.0), pc.suit_color, true)
	CwUITheme.draw_vector_icon(self, &"helmet", Vector2(r.position.x + 36.0, r.position.y + 32.0), 17.0, pc.suit_color, CwUITheme.INK_BLACK)

	draw_string(CwUITheme.font_black(), Vector2(r.position.x + 62.0, r.position.y + 27.0), "OPERATORE #%d" % (pc.player_slot + 1), HORIZONTAL_ALIGNMENT_LEFT, 140.0, 13, CwUITheme.TEXT_MUTED)
	if pc.solo_defib_charges > 0 and (_players_root == null or _players_root.get_child_count() <= 1):
		draw_string(CwUITheme.font_mono(), Vector2(r.end.x - 86.0, r.position.y + 27.0), "DEFIB x%d" % pc.solo_defib_charges, HORIZONTAL_ALIGNMENT_RIGHT, 72.0, 11, CwUITheme.RADIO_CYAN)
	draw_string(CwUITheme.font_black(), Vector2(r.position.x + 62.0, r.position.y + 47.0), status_txt, HORIZONTAL_ALIGNMENT_LEFT, 215.0, 15, status_col)

	# Stamina 10-segment bar
	CwUITheme.draw_vector_icon(self, &"bolt", Vector2(r.position.x + 26.0, r.position.y + 66.0), 8.5, CwUITheme.HAZARD_YELLOW, CwUITheme.INK_BLACK)
	var stam_ratio: float = clampf(pc.stamina / maxf(pc.max_stamina, 1.0), 0.0, 1.0)
	var segs: int = 10
	var active_s: int = roundi(stam_ratio * float(segs))
	var bx0: float = r.position.x + 42.0
	var bw: float = w - 58.0
	var sw: float = (bw - float(segs - 1) * 3.0) / float(segs)
	for i: int in range(segs):
		var sx: float = bx0 + float(i) * (sw + 3.0)
		var bar_r := Rect2(sx, r.position.y + 60.0, sw, 11.0)
		var bar_col: Color = (CwUITheme.ALERT_RED if stam_ratio < 0.25 else CwUITheme.HAZARD_YELLOW) if i < active_s else CwUITheme.STEEL_PANEL
		draw_rect(bar_r, bar_col)
		draw_rect(bar_r, CwUITheme.INK_BLACK, false, 1.6)

	# Voice oscilloscope (6 bars) + comms mode tag
	var v_lbl: String = "RADIO ON-AIR" if pc.is_local_transmitting_radio() else "VOCE PROSSIMITÀ"
	var v_col: Color = CwUITheme.VISOR_GREEN if pc.is_local_transmitting_radio() else CwUITheme.TEXT_MUTED
	draw_string(CwUITheme.font_mono(), Vector2(r.position.x + 20.0, r.position.y + 92.0), v_lbl, HORIZONTAL_ALIGNMENT_LEFT, 150.0, 11, v_col)

	for b: int in range(6):
		var bx: float = r.end.x - 84.0 + float(b) * 11.0
		var thr: float = float(b) / 6.0
		var active_v: bool = pc.voice_level > thr + 0.04
		var bh: float = 5.0 + float(b) * 1.8
		var vr := Rect2(bx, r.position.y + 94.0 - bh, 7.0, bh)
		draw_rect(vr, CwUITheme.VISOR_GREEN if active_v else CwUITheme.STEEL_PANEL)
		draw_rect(vr, CwUITheme.INK_BLACK, false, 1.4)


func _draw_held_item_panel(pc: PlayerController) -> void:
	var item: PickupItem = pc.held_item
	if not is_instance_valid(item):
		var sm_w: float = 236.0
		var sm_h: float = 46.0
		var sr := Rect2(size.x - sm_w - 18.0, size.y - sm_h - 18.0, sm_w, sm_h)
		CwUITheme.draw_chamfer_plate(self, sr, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 2.8, 9.0, Vector2(4.0, 5.0), CwUITheme.STEEL_LIGHT, false)
		draw_string(CwUITheme.font_bold(), Vector2(sr.position.x + 18.0, sr.position.y + 28.0), "MANI LIBERE · [ESC] MENU", HORIZONTAL_ALIGNMENT_LEFT, sm_w - 30.0, 12, CwUITheme.TEXT_MUTED)
		return

	var w: float = 314.0
	var h: float = 104.0
	var r := Rect2(size.x - w - 18.0, size.y - h - 18.0, w, h)

	var icon_id: StringName = &"battery"
	var title: String = item.item_id.to_upper()
	var state_line: String = ""
	var hint_line: String = "[G] LASCIA · [RMB] LANCIA"
	var accent: Color = CwUITheme.HAZARD_YELLOW
	var meter_ratio: float = -1.0
	var meter_col: Color = CwUITheme.VISOR_GREEN

	if item is DynamoFlashlight:
		var fl := item as DynamoFlashlight
		icon_id = &"flashlight"
		title = "TORCIA A DINAMO"
		meter_ratio = fl.get_battery_ratio()
		meter_col = CwUITheme.VISOR_GREEN if meter_ratio > 0.35 else (CwUITheme.HAZARD_YELLOW if meter_ratio > 0.18 else CwUITheme.ALERT_RED)
		var state_tag: String = "DINAMO IN CARICA!" if fl.is_cranking else ("ACCESA" if fl.is_on else "SPENTA")
		state_line = "%s · %d%%" % [state_tag, roundi(meter_ratio * 100.0)]
		hint_line = "[LMB] LUCE · [F] MANOVELLA · [G] POSA"
		accent = CwUITheme.VISOR_GREEN if fl.is_on else CwUITheme.HAZARD_YELLOW
	elif item is WalkieTalkie:
		var wt := item as WalkieTalkie
		icon_id = &"radio"
		title = "WALKIE-TALKIE"
		accent = CwUITheme.VISOR_GREEN if wt.is_transmitting else (CwUITheme.RADIO_CYAN if wt.is_receiving else CwUITheme.TEXT_MUTED)
		if not wt.radio_enabled:
			state_line = "SPENTO"
		elif wt.is_transmitting:
			state_line = "ON-AIR TX · STATIC %d%%" % roundi(wt.interference_level * 100.0)
		elif wt.interference_level > 0.25:
			state_line = "INTERFERENZA 50Hz (%d%%)" % roundi(wt.interference_level * 100.0)
		else:
			state_line = "CH-04 IN ASCOLTO"
		hint_line = "[V / LMB] TRASMETTI · [F] ON/OFF"
	elif item is CablePlug:
		var cp := item as CablePlug
		icon_id = &"plug"
		title = "SPINA CAVO INDUSTRIALE"
		if cp.parent_cable is PowerCable:
			var cab := cp.parent_cable as PowerCable
			var len_now: float = cab.plug_a.global_position.distance_to(cab.plug_b.global_position)
			meter_ratio = clampf(len_now / maxf(cab.max_length, 0.1), 0.0, 1.0)
			meter_col = CwUITheme.ALERT_RED if meter_ratio > 0.90 else (CwUITheme.HAZARD_YELLOW if meter_ratio > 0.72 else CwUITheme.RADIO_CYAN)
			state_line = "TESO: %.1f / %.1fm%s" % [len_now, cab.max_length, " · 220V!" if cab.is_energized else ""]
		else:
			state_line = "PRONTA ALL'INNESTO"
		hint_line = "[E] COLLEGA A PRESA · [G] POSA"
		accent = CwUITheme.SAFETY_ORANGE
	elif item.item_id == "industrial_fuse":
		icon_id = &"fuse"
		title = "FUSIBILE INDUSTRIALE 30A"
		state_line = "NECESSARIO PER CABINE SECONDARIE"
		hint_line = "[E] INSERISCI IN PORTAFUSIBILE"
		accent = CwUITheme.HAZARD_YELLOW
	elif item is BatteryPackItem:
		icon_id = &"battery"
		title = "PACCO BATTERIA SILENZIOSO"
		state_line = "RICARICA TORCIA SENZA RUMORE"
		hint_line = "[E] SU TORCIA / [G] POSA"
		accent = CwUITheme.VISOR_GREEN

	CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.2, 12.0, Vector2(5.0, 6.0), accent, true)
	CwUITheme.draw_vector_icon(self, icon_id, Vector2(r.position.x + 36.0, r.position.y + 34.0), 17.0, accent, CwUITheme.INK_BLACK)
	draw_string(CwUITheme.font_black(), Vector2(r.position.x + 64.0, r.position.y + 28.0), title, HORIZONTAL_ALIGNMENT_LEFT, w - 80.0, 14, CwUITheme.PAPER_CREAM)
	draw_string(CwUITheme.font_mono(), Vector2(r.position.x + 64.0, r.position.y + 49.0), state_line, HORIZONTAL_ALIGNMENT_LEFT, w - 80.0, 12, accent)

	if meter_ratio >= 0.0:
		var bar_r := Rect2(r.position.x + 20.0, r.position.y + 62.0, w - 38.0, 10.0)
		draw_rect(bar_r, CwUITheme.STEEL_PANEL)
		draw_rect(Rect2(bar_r.position, Vector2(bar_r.size.x * meter_ratio, bar_r.size.y)), meter_col)
		draw_rect(bar_r, CwUITheme.INK_BLACK, false, 1.8)

	draw_string(CwUITheme.font_bold(), Vector2(r.position.x + 20.0, r.end.y - 12.0), hint_line, HORIZONTAL_ALIGNMENT_LEFT, w - 32.0, 11, CwUITheme.TEXT_MUTED)


func _draw_reticle_and_prompt(pc: PlayerController) -> void:
	var c: Vector2 = size * 0.5
	var hovered: Interactable = pc.get_hovered_interactable()
	if not is_instance_valid(hovered):
		draw_circle(c, 3.8, CwUITheme.INK_BLACK)
		draw_circle(c, 2.2, CwUITheme.PAPER_CREAM)
		return

	# Expanded cel-shaded crosshair brackets
	var b: float = 12.0
	var s: float = 5.0
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var corner := c + Vector2(sx * b, sy * b)
			draw_line(corner, corner - Vector2(sx * s, 0.0), CwUITheme.HAZARD_YELLOW, 2.8, true)
			draw_line(corner, corner - Vector2(0.0, sy * s), CwUITheme.HAZARD_YELLOW, 2.8, true)
	draw_circle(c, 2.5, CwUITheme.HAZARD_YELLOW)

	# Hold progress arc
	var hold_ratio: float = pc.get_hold_progress_ratio()
	if hold_ratio > 0.01:
		draw_arc(c, 22.0, -PI * 0.5, -PI * 0.5 + TAU * hold_ratio, 28, CwUITheme.INK_BLACK, 7.0, true)
		draw_arc(c, 22.0, -PI * 0.5, -PI * 0.5 + TAU * hold_ratio, 28, CwUITheme.VISOR_GREEN, 3.6, true)

	var prompt_txt: String = _describe_interactable(hovered, pc)
	var pw: float = clampf(float(prompt_txt.length()) * 9.2 + 34.0, 175.0, 380.0)
	var pr := Rect2(c.x - pw * 0.5, c.y + 28.0, pw, 34.0)
	CwUITheme.draw_chamfer_plate(self, pr, CwUITheme.STEEL_DARK, CwUITheme.HAZARD_YELLOW, 2.4, 8.0, Vector2(3.0, 4.0), Color(0, 0, 0, 0), false)
	draw_string(CwUITheme.font_black(), Vector2(pr.position.x + 10.0, pr.position.y + 22.0), prompt_txt, HORIZONTAL_ALIGNMENT_CENTER, pw - 20.0, 13, CwUITheme.PAPER_CREAM)


func _describe_interactable(area: Interactable, pc: PlayerController) -> String:
	var owner_node: Node = area.get_parent()
	if owner_node is PlayerController:
		return "[TIENI E] RIANIMA COMPAGNO"
	if area.name == "HostBeaconButtonInteractable":
		return "[E] AVVIA SERVER CO-OP (HOST)"
	if area.name == "JoinFreqButtonInteractable":
		return "[E] CONNETTI A PARTITA (JOIN)"
	if area.name == "NewRoundInteractable":
		return "[TIENI E] CHIUDI ESTRAZIONE / NUOVO TURNO"
	if owner_node is IndustrialLever:
		var lv := owner_node as IndustrialLever
		return "[E] DISATTIVA LEVA" if lv.is_on else "[E] AZIONA LEVA"
	if owner_node is PowerSocket:
		var ps := owner_node as PowerSocket
		if is_instance_valid(pc.held_item) and pc.held_item is CablePlug:
			return "[E] COLLEGA SPINA (380V ALTA TENSIONE!)" if ps.is_high_voltage else "[E] COLLEGA SPINA"
		return "PRESA ALTA TENSIONE 380V" if ps.is_high_voltage else "PRESA INDUSTRIALE (SERVE SPINA)"
	if owner_node is FuseSocket:
		var fs := owner_node as FuseSocket
		if fs.has_valid_fuse():
			return "[E] ESTRAI FUSIBILE"
		if is_instance_valid(pc.held_item) and pc.held_item.item_id == "industrial_fuse":
			return "[E] INSERISCI FUSIBILE"
		return "PORTA-FUSIBILE (SERVE FUSIBILE 30A)"
	if owner_node is CablePlug:
		var cp := owner_node as CablePlug
		return "[E] SCOLLEGA E PRENDI SPINA" if cp.attached_socket != null else "[E] RACCOGLI SPINA"
	if owner_node is DynamoFlashlight:
		return "[E] RACCOGLI TORCIA A DINAMO"
	if owner_node is WalkieTalkie:
		return "[E] RACCOGLI WALKIE-TALKIE"
	if owner_node is BatteryPackItem:
		return "[E] RICARICA / PRENDI BATTERIA"
	if owner_node is PickupItem:
		var pi := owner_node as PickupItem
		if pi.item_id == "industrial_fuse":
			return "[E] RACCOGLI FUSIBILE 30A"
		return "[E] RACCOGLI OGGETTO"
	return "[TIENI E] INTERAGISCI" if area.hold_duration > 0.0 else "[E] INTERAGISCI"


func _draw_event_banner() -> void:
	var progress: float = clampf(_banner_timer / maxf(_banner_total, 0.1), 0.0, 1.0)
	var ease_y: float = 1.0
	if progress > 0.88:
		ease_y = (1.0 - progress) / 0.12
	elif progress < 0.15:
		ease_y = progress / 0.15
	var bw: float = 540.0
	var bh: float = 68.0
	var y_pos: float = lerpf(-80.0, 94.0, clampf(ease_y, 0.0, 1.0))
	var r := Rect2((size.x - bw) * 0.5, y_pos, bw, bh)
	CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.4, 12.0, Vector2(6.0, 7.0), Color(0, 0, 0, 0), false)
	CwUITheme.draw_hazard_bar(self, Rect2(r.position.x + 12.0, r.position.y + 6.0, bw - 24.0, 8.0), _banner_color, CwUITheme.INK_BLACK, 12.0)
	draw_string(CwUITheme.font_black(), Vector2(r.position.x + 18.0, r.position.y + 38.0), _banner_text, HORIZONTAL_ALIGNMENT_CENTER, bw - 36.0, 18, _banner_color)
	draw_string(CwUITheme.font_bold(), Vector2(r.position.x + 18.0, r.position.y + 57.0), _banner_sub, HORIZONTAL_ALIGNMENT_CENTER, bw - 36.0, 12, CwUITheme.PAPER_CREAM)


func _get_local_player() -> PlayerController:
	if not is_instance_valid(_players_root):
		return null
	for ch: Node in _players_root.get_children():
		if ch is PlayerController and (ch as PlayerController).is_local_player:
			return ch as PlayerController
	return null
