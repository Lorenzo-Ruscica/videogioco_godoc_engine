class_name UIManager
extends CanvasLayer

enum Screen {
	MAIN_MENU,
	PAUSED,
	SETTINGS,
	COOP_PANEL,
	IN_GAME,
}

const SETTINGS_PATH := "user://settings.cfg"
const BACKDROP_SHADER: Shader = preload("res://assets/shaders/cw_ui_backdrop.gdshader")
const OUTLINE_SHADER: Shader = preload("res://assets/shaders/cw_depth_normal_outline.gdshader")

var current_screen: Screen = Screen.MAIN_MENU
var _return_screen: Screen = Screen.MAIN_MENU

# Persistent settings values
var master_volume: float = 0.85
var voice_gain: float = 1.0
var mic_enabled: bool = true
var fullscreen_enabled: bool = false
var vsync_enabled: bool = true
var fov_deg: float = 75.0
var msaa_level: int = 2 # 0=Off, 1=2x, 2=4x
var volumetric_fog_enabled: bool = true
var outline_thickness: float = 1.05
var mouse_sensitivity_mult: float = 1.0
var invert_y: bool = false
var hud_enabled: bool = true
var preferred_suit_slot: int = 0

var _main_scene: Node = null
var _players_root: Node = null
var _game_loop: GameLoopManager = null
var _network_manager: NetworkManager = null
var _voice_manager: VoiceChatManager = null

var _backdrop_rect: ColorRect = null
var _hud: GameHUD = null
var _overlay_root: Control = null
var _canvas_artist: _MenuCanvasArtist = null
var _main_menu_box: VBoxContainer = null
var _suit_picker: CwWidgets.CwSuitPicker = null
var _pause_box: VBoxContainer = null
var _settings_root: Control = null
var _settings_tabs: Array[CwWidgets.CwTabButton] = []
var _settings_pages: Array[VBoxContainer] = []
var _coop_root: Control = null
var _coop_tabs: Array[CwWidgets.CwTabButton] = []
var _coop_host_page: VBoxContainer = null
var _coop_join_page: VBoxContainer = null
var _host_idle_box: VBoxContainer = null
var _host_active_box: VBoxContainer = null
var _join_form_box: VBoxContainer = null
var _join_connected_box: VBoxContainer = null
var _coop_status_artist: _CoopStatusWidget = null
var _client_status_artist: _CoopStatusWidget = null
var _host_addr_pills_box: HBoxContainer = null
var _host_upnp_label: Label = null
var _host_code_field: LineEdit = null
var _btn_copy_code: CwWidgets.CwMiniButton = null
var _host_code_sub_label: Label = null
var _btn_host_enter_game: CwWidgets.CwActionCard = null
var _join_code_input: LineEdit = null
var _btn_paste_code: CwWidgets.CwMiniButton = null
var _join_feedback_label: Label = null
var _join_feedback_panel: PanelContainer = null
var _btn_join_connect: CwWidgets.CwActionCard = null
var _lan_lobbies_box: VBoxContainer = null
var _lan_empty_label: Label = null
var _active_coop_tab: int = 0
var _selected_host_addr_idx: int = 0
var _host_addr_user_picked: bool = false
var _host_addr_options: Array[Dictionary] = []
var _copy_feedback_timer: float = 0.0
var _paste_feedback_timer: float = 0.0
var _join_feedback_kind: StringName = &"neutral"
var _join_feedback_base_text: String = ""
var _menu_cam: Camera3D = null
var _ui_audio: AudioStreamPlayer = null
var _clock: float = 0.0
var _active_settings_tab: int = 0


class _MenuCanvasArtist extends Control:
	var owner_ui: UIManager = null

	func _draw() -> void:
		if owner_ui == null:
			return
		var scr: int = int(owner_ui.current_screen)
		if scr == Screen.MAIN_MENU:
			_draw_main_menu_chrome()
		elif scr == Screen.PAUSED:
			_draw_pause_chrome()
		elif scr == Screen.SETTINGS:
			_draw_center_frame("CONFIGURAZIONE SISTEMA", "IMPOSTAZIONI AUDIO, GRAFICA E COMANDI", CwUITheme.HAZARD_YELLOW, Vector2(780.0, 560.0))
		elif scr == Screen.COOP_PANEL:
			_draw_center_frame("GIOCA IN CO-OP (2–4 GIOCATORI)", "CREA UNA STANZA E INVIA IL CODICE, OPPURE ENTRA CON UN AMICO", CwUITheme.RADIO_CYAN, Vector2(740.0, 584.0))

	func _draw_main_menu_chrome() -> void:
		# Left stylized title header plaque
		var logo_r := Rect2(54.0, 38.0, 490.0, 126.0)
		CwUITheme.draw_chamfer_plate(self, logo_r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 4.0, 16.0, Vector2(7.0, 8.0), Color(0, 0, 0, 0), true)
		CwUITheme.draw_hazard_bar(self, Rect2(logo_r.position.x + 16.0, logo_r.position.y + 10.0, logo_r.size.x - 32.0, 11.0), CwUITheme.HAZARD_YELLOW, CwUITheme.INK_BLACK, 14.0)
		draw_string(CwUITheme.font_black(), Vector2(logo_r.position.x + 26.0, logo_r.position.y + 74.0), "SOTTO TENSIONE", HORIZONTAL_ALIGNMENT_LEFT, 440.0, 42, CwUITheme.PAPER_CREAM)
		draw_string(CwUITheme.font_bold(), Vector2(logo_r.position.x + 28.0, logo_r.position.y + 105.0), "SQUADRA MANUTENZIONE ABISSALE · HORROR CO-OP", HORIZONTAL_ALIGNMENT_LEFT, 440.0, 13, CwUITheme.HAZARD_YELLOW)

		# Suit picker badge bottom-right
		var suit_r := Rect2(size.x - 392.0, size.y - 166.0, 356.0, 134.0)
		CwUITheme.draw_chamfer_plate(self, suit_r, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.2, 12.0, Vector2(5.0, 6.0), CwUITheme.HAZARD_YELLOW, true)
		draw_string(CwUITheme.font_black(), Vector2(suit_r.position.x + 20.0, suit_r.position.y + 28.0), "COLORE TUTA HAZMAT", HORIZONTAL_ALIGNMENT_LEFT, 310.0, 14, CwUITheme.PAPER_CREAM)

	func _draw_pause_chrome() -> void:
		var pr := Rect2((size.x - 460.0) * 0.5, 44.0, 460.0, 96.0)
		CwUITheme.draw_chamfer_plate(self, pr, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.6, 14.0, Vector2(6.0, 7.0), Color(0, 0, 0, 0), true)
		CwUITheme.draw_hazard_bar(self, Rect2(pr.position.x + 14.0, pr.position.y + 8.0, pr.size.x - 28.0, 9.0), CwUITheme.HAZARD_YELLOW, CwUITheme.INK_BLACK, 12.0)
		draw_string(CwUITheme.font_black(), Vector2(pr.position.x + 20.0, pr.position.y + 56.0), "TURNO IN PAUSA", HORIZONTAL_ALIGNMENT_CENTER, pr.size.x - 40.0, 28, CwUITheme.PAPER_CREAM)
		var round_id: int = int(owner_ui._main_scene.get("current_round")) if is_instance_valid(owner_ui._main_scene) else 1
		var seed_id: int = int(owner_ui._main_scene.get("current_seed")) if is_instance_valid(owner_ui._main_scene) else 0
		draw_string(CwUITheme.font_mono(), Vector2(pr.position.x + 20.0, pr.position.y + 80.0), "TURNO #%02d · IMPIANTO SEED %d" % [round_id, seed_id], HORIZONTAL_ALIGNMENT_CENTER, pr.size.x - 40.0, 12, CwUITheme.TEXT_MUTED)

	func _draw_center_frame(title: String, sub: String, accent: Color, frame_sz: Vector2) -> void:
		var fr := Rect2((size - frame_sz) * 0.5, frame_sz)
		CwUITheme.draw_chamfer_plate(self, fr, CwUITheme.STEEL_DARK, CwUITheme.INK_BLACK, 3.8, 16.0, Vector2(7.0, 8.0), Color(0, 0, 0, 0), true)
		CwUITheme.draw_hazard_bar(self, Rect2(fr.position.x + 16.0, fr.position.y + 10.0, fr.size.x - 32.0, 10.0), accent, CwUITheme.INK_BLACK, 14.0)
		draw_string(CwUITheme.font_black(), Vector2(fr.position.x + 26.0, fr.position.y + 54.0), title, HORIZONTAL_ALIGNMENT_LEFT, fr.size.x - 52.0, 24, CwUITheme.PAPER_CREAM)
		draw_string(CwUITheme.font_bold(), Vector2(fr.position.x + 26.0, fr.position.y + 74.0), sub, HORIZONTAL_ALIGNMENT_LEFT, fr.size.x - 52.0, 12, accent)


class _CoopStatusWidget extends Control:
	var network_manager: NetworkManager = null

	func _init() -> void:
		custom_minimum_size = Vector2(670.0, 76.0)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size - Vector2(4.0, 4.0))
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_PANEL, CwUITheme.INK_BLACK, 2.6, 8.0, Vector2(3.0, 3.0), Color(0, 0, 0, 0), false)
		var count: int = network_manager.get_active_player_count() if is_instance_valid(network_manager) else 1
		var mode_str: String = "SOLO (OFFLINE)"
		var mode_col: Color = CwUITheme.HAZARD_YELLOW
		if is_instance_valid(network_manager):
			if network_manager.mode == NetworkManager.Mode.HOST:
				mode_str = "● STANZA APERTA · SQUADRA %d/4 GIOCATORI" % count
				mode_col = CwUITheme.VISOR_GREEN
			elif network_manager.mode == NetworkManager.Mode.CLIENT:
				if network_manager.is_client_connected:
					mode_str = "● CONNESSO ALLA SQUADRA (%s) · %d/4 GIOCATORI" % [network_manager.target_ip, count]
					mode_col = CwUITheme.RADIO_CYAN
				else:
					mode_str = "● CONNESSIONE IN CORSO A %s..." % network_manager.target_ip
					mode_col = CwUITheme.HAZARD_YELLOW
		draw_string(CwUITheme.font_black(), Vector2(14.0, 22.0), mode_str, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 28.0, 13, mode_col)

		var occ := [true, false, false, false]
		var local_slot: int = 0
		if is_instance_valid(network_manager):
			occ = [false, false, false, false]
			var my_id: int = multiplayer.get_unique_id() if multiplayer.has_multiplayer_peer() else 1
			for pv: Variant in network_manager.peer_slots.keys():
				var s: int = int(network_manager.peer_slots[pv])
				if s >= 0 and s < 4:
					occ[s] = true
					if int(pv) == my_id:
						local_slot = s

		var slot_w: float = (r.size.x - 46.0) / 4.0
		for i: int in range(4):
			var sr := Rect2(14.0 + float(i) * (slot_w + 6.0), 31.0, slot_w, 34.0)
			var active: bool = occ[i]
			CwUITheme.draw_chamfer_plate(self, sr, CwUITheme.STEEL_DARK if active else CwUITheme.INK_BLACK, PlayerController.CREW_COLORS[i] if active else CwUITheme.STEEL_LIGHT, 2.0, 5.0, Vector2.ZERO, Color(0, 0, 0, 0), false)
			CwUITheme.draw_vector_icon(self, &"helmet", sr.position + Vector2(18.0, 17.0), 9.0, PlayerController.CREW_COLORS[i] if active else CwUITheme.STEEL_LIGHT, CwUITheme.INK_BLACK)
			var tag_txt: String = "LIBERO"
			if active:
				if i == local_slot and is_instance_valid(network_manager) and network_manager.mode == NetworkManager.Mode.HOST:
					tag_txt = "TU (HOST)"
				elif i == local_slot:
					tag_txt = "TU"
				else:
					tag_txt = "AMICO #%d" % (i + 1)
			draw_string(CwUITheme.font_mono(), Vector2(sr.position.x + 32.0, sr.position.y + 21.0), tag_txt, HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 36.0, 11, CwUITheme.PAPER_CREAM if active else CwUITheme.TEXT_MUTED)


class _HostStepsPlate extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(670.0, 126.0)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size - Vector2(4.0, 4.0))
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_PANEL, CwUITheme.INK_BLACK, 2.8, 10.0, Vector2(3.0, 4.0), Color(0, 0, 0, 0), false)
		draw_string(CwUITheme.font_black(), Vector2(18.0, 26.0), "COME GIOCARE INSIEME IN 3 PASSAGGI:", HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 36.0, 13, CwUITheme.HAZARD_YELLOW)

		var steps: Array[Dictionary] = [
			{"num": "1", "title": "APRI LA STANZA", "desc": "Clicca il tasto verde qui sotto."},
			{"num": "2", "title": "COPIA IL CODICE", "desc": "Appare grande + tasto COPIA."},
			{"num": "3", "title": "INVIALO ALL'AMICO", "desc": "Lo incolla o entra dal Wi-Fi."},
		]
		var col_w: float = (r.size.x - 44.0) / 3.0
		for i: int in range(3):
			var bx: float = 14.0 + float(i) * (col_w + 8.0)
			var sr := Rect2(bx, 38.0, col_w, 72.0)
			CwUITheme.draw_chamfer_plate(self, sr, CwUITheme.STEEL_DARK, CwUITheme.STEEL_LIGHT, 2.0, 7.0, Vector2.ZERO, Color(0, 0, 0, 0), false)
			var badge := Rect2(sr.position.x + 10.0, sr.position.y + 10.0, 24.0, 24.0)
			CwUITheme.draw_chamfer_plate(self, badge, CwUITheme.HAZARD_YELLOW, CwUITheme.INK_BLACK, 2.0, 5.0, Vector2.ZERO, Color(0, 0, 0, 0), false)
			draw_string(CwUITheme.font_black(), Vector2(badge.position.x, badge.position.y + 17.0), String(steps[i]["num"]), HORIZONTAL_ALIGNMENT_CENTER, 24.0, 14, CwUITheme.INK_BLACK)
			draw_string(CwUITheme.font_black(), Vector2(sr.position.x + 42.0, sr.position.y + 27.0), String(steps[i]["title"]), HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 50.0, 12, CwUITheme.PAPER_CREAM)
			draw_string(CwUITheme.font_bold(), Vector2(sr.position.x + 12.0, sr.position.y + 54.0), String(steps[i]["desc"]), HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 22.0, 11, CwUITheme.TEXT_MUTED)


func _ready() -> void:
	layer = 20
	add_to_group("ui_manager")
	CwWidgets.on_hover_sfx = Callable(self, "_play_ui_hover")
	CwWidgets.on_click_sfx = Callable(self, "_play_ui_click")
	_load_settings()
	_build_ui_tree()


func configure(
	main_scene: Node,
	players_root: Node,
	game_loop: GameLoopManager,
	network_manager: NetworkManager,
	voice_manager: VoiceChatManager
) -> void:
	_main_scene = main_scene
	_players_root = players_root
	_game_loop = game_loop
	_network_manager = network_manager
	_voice_manager = voice_manager

	if is_instance_valid(_hud):
		_hud.configure(_main_scene, _players_root, _game_loop, _network_manager)
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.network_manager = _network_manager
	if is_instance_valid(_client_status_artist):
		_client_status_artist.network_manager = _network_manager
	if is_instance_valid(_network_manager):
		if not _network_manager.mode_changed.is_connected(_on_network_mode_changed):
			_network_manager.mode_changed.connect(_on_network_mode_changed)
		if not _network_manager.crew_roster_changed.is_connected(_on_crew_roster_changed):
			_network_manager.crew_roster_changed.connect(_on_crew_roster_changed)
		if not _network_manager.connection_status_changed.is_connected(_on_connection_status_changed):
			_network_manager.connection_status_changed.connect(_on_connection_status_changed)
		if not _network_manager.lan_lobbies_updated.is_connected(_on_lan_lobbies_updated):
			_network_manager.lan_lobbies_updated.connect(_on_lan_lobbies_updated)
		if not _network_manager.host_addresses_updated.is_connected(_on_host_addresses_updated):
			_network_manager.host_addresses_updated.connect(_on_host_addresses_updated)

	_setup_menu_camera()
	_apply_settings_to_runtime()

	var auto_play: bool = DisplayServer.get_name() == "headless" or _has_net_cli_arg()
	set_screen(Screen.IN_GAME if auto_play else Screen.MAIN_MENU)


func _has_net_cli_arg() -> bool:
	for a: String in OS.get_cmdline_args():
		if a == "--host" or a.begins_with("--join"):
			return true
	for a: String in OS.get_cmdline_user_args():
		if a == "--host" or a.begins_with("--join"):
			return true
	return false


func _build_ui_tree() -> void:
	_ui_audio = AudioStreamPlayer.new()
	_ui_audio.name = "UIAudio"
	_ui_audio.volume_db = -8.0
	add_child(_ui_audio)

	var root_ctrl := Control.new()
	root_ctrl.name = "UIRoot"
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root_ctrl)

	_backdrop_rect = ColorRect.new()
	_backdrop_rect.name = "MenuBackdrop"
	_backdrop_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var b_mat := ShaderMaterial.new()
	b_mat.shader = BACKDROP_SHADER
	_backdrop_rect.material = b_mat
	root_ctrl.add_child(_backdrop_rect)

	_hud = GameHUD.new()
	_hud.name = "GameHUD"
	root_ctrl.add_child(_hud)

	_overlay_root = Control.new()
	_overlay_root.name = "MenuOverlay"
	_overlay_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(_overlay_root)

	_canvas_artist = _MenuCanvasArtist.new()
	_canvas_artist.owner_ui = self
	_canvas_artist.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas_artist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_root.add_child(_canvas_artist)

	_build_main_menu()
	_build_pause_menu()
	_build_settings_panel()
	_build_coop_panel()


func _build_main_menu() -> void:
	_main_menu_box = VBoxContainer.new()
	_main_menu_box.name = "MainMenuCards"
	_main_menu_box.position = Vector2(54.0, 194.0)
	_main_menu_box.custom_minimum_size = Vector2(410.0, 380.0)
	_main_menu_box.add_theme_constant_override("separation", 10)
	_overlay_root.add_child(_main_menu_box)

	var c_solo := CwWidgets.CwActionCard.new("GIOCA IN SOLO", "AVVIA TURNO DI MANUTENZIONE IMMEDIATO", &"play", CwUITheme.HAZARD_YELLOW, true)
	c_solo.pressed.connect(start_solo_play)
	_main_menu_box.add_child(c_solo)

	var c_host := CwWidgets.CwActionCard.new("OSPITA CO-OP (HOST)", "CREA UNA STANZA E CONDIVIDI IL CODICE CON GLI AMICI", &"crew", CwUITheme.VISOR_GREEN, false)
	c_host.pressed.connect(func() -> void:
		open_coop_panel(Screen.MAIN_MENU, 0)
	)
	_main_menu_box.add_child(c_host)

	var c_join := CwWidgets.CwActionCard.new("UNISCITI A SQUADRA", "INCOLLA IL CODICE STANZA O ENTRA DAL WI-FI", &"radio", CwUITheme.RADIO_CYAN, false)
	c_join.pressed.connect(func() -> void:
		open_coop_panel(Screen.MAIN_MENU, 1)
	)
	_main_menu_box.add_child(c_join)

	var c_set := CwWidgets.CwActionCard.new("IMPOSTAZIONI", "AUDIO, MICROFONO 3D, GRAFICA & COMANDI", &"wrench", CwUITheme.SAFETY_ORANGE, false)
	c_set.pressed.connect(func() -> void:
		open_settings(Screen.MAIN_MENU)
	)
	_main_menu_box.add_child(c_set)

	var c_quit := CwWidgets.CwActionCard.new("ESCI DAL GIOCO", "CHIUDI LA SESSIONE CORRENTE", &"exit", CwUITheme.ALERT_RED, false)
	c_quit.pressed.connect(func() -> void:
		if get_tree() != null:
			get_tree().quit()
	)
	_main_menu_box.add_child(c_quit)

	_suit_picker = CwWidgets.CwSuitPicker.new()
	_suit_picker.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_suit_picker.offset_left = -382.0
	_suit_picker.offset_top = -126.0
	_suit_picker.offset_right = -46.0
	_suit_picker.offset_bottom = -38.0
	_suit_picker.set_selected_silent(preferred_suit_slot)
	_suit_picker.suit_selected.connect(_on_suit_selected)
	_overlay_root.add_child(_suit_picker)


func _build_pause_menu() -> void:
	_pause_box = VBoxContainer.new()
	_pause_box.name = "PauseCards"
	_pause_box.set_anchors_preset(Control.PRESET_CENTER)
	_pause_box.offset_left = -200.0
	_pause_box.offset_top = -90.0
	_pause_box.offset_right = 200.0
	_pause_box.offset_bottom = 260.0
	_pause_box.add_theme_constant_override("separation", 10)
	_overlay_root.add_child(_pause_box)

	var c_resume := CwWidgets.CwActionCard.new("RIPRENDI TURNO", "TORNA AL CONTROLLO IN PRIMA PERSONA", &"play", CwUITheme.VISOR_GREEN, true)
	c_resume.pressed.connect(func() -> void:
		set_screen(Screen.IN_GAME)
	)
	_pause_box.add_child(c_resume)

	var c_coop := CwWidgets.CwActionCard.new("CO-OP & SQUADRA", "CODICE STANZA, AMICI E CONNESSIONE", &"crew", CwUITheme.RADIO_CYAN, false)
	c_coop.pressed.connect(func() -> void:
		open_coop_panel(Screen.PAUSED, -1)
	)
	_pause_box.add_child(c_coop)

	var c_set := CwWidgets.CwActionCard.new("IMPOSTAZIONI", "AUDIO, MICROFONO, GRAFICA E CONTROLLI", &"wrench", CwUITheme.HAZARD_YELLOW, false)
	c_set.pressed.connect(func() -> void:
		open_settings(Screen.PAUSED)
	)
	_pause_box.add_child(c_set)

	var c_reroll := CwWidgets.CwActionCard.new("RIGENERA IMPIANTO", "GENERA UNA NUOVA MAPPA PROCEDURALE", &"bolt", CwUITheme.SAFETY_ORANGE, false)
	c_reroll.pressed.connect(func() -> void:
		if is_instance_valid(_main_scene) and _main_scene.has_method("start_next_round"):
			_main_scene.call("start_next_round")
		set_screen(Screen.IN_GAME)
	)
	_pause_box.add_child(c_reroll)

	var c_main := CwWidgets.CwActionCard.new("MENÙ PRINCIPALE", "TORNA ALLA SCHERMATA INIZIALE", &"exit", CwUITheme.ALERT_RED, false)
	c_main.pressed.connect(func() -> void:
		if is_instance_valid(_network_manager) and _network_manager.is_multiplayer_active():
			_network_manager.disconnect_network()
		set_screen(Screen.MAIN_MENU)
	)
	_pause_box.add_child(c_main)


func _build_settings_panel() -> void:
	_settings_root = Control.new()
	_settings_root.name = "SettingsPanel"
	_settings_root.set_anchors_preset(Control.PRESET_CENTER)
	_settings_root.offset_left = -360.0
	_settings_root.offset_top = -188.0
	_settings_root.offset_right = 360.0
	_settings_root.offset_bottom = 260.0
	_overlay_root.add_child(_settings_root)

	var tab_bar := HBoxContainer.new()
	tab_bar.position = Vector2(0.0, 0.0)
	tab_bar.add_theme_constant_override("separation", 10)
	_settings_root.add_child(tab_bar)

	_settings_tabs.clear()
	_settings_pages.clear()
	var tab_titles: PackedStringArray = ["AUDIO & VOCE", "GRAFICA", "COMANDI & HUD"]
	for i: int in range(tab_titles.size()):
		var tb := CwWidgets.CwTabButton.new(tab_titles[i])
		tb.is_active = (i == 0)
		var idx: int = i
		tb.selected.connect(func() -> void:
			_switch_settings_tab(idx)
		)
		tab_bar.add_child(tb)
		_settings_tabs.append(tb)

		var page := VBoxContainer.new()
		page.position = Vector2(0.0, 56.0)
		page.custom_minimum_size = Vector2(720.0, 310.0)
		page.add_theme_constant_override("separation", 10)
		page.visible = (i == 0)
		_settings_root.add_child(page)
		_settings_pages.append(page)

	# Page 0: AUDIO & VOCE
	var sl_master := CwWidgets.CwBarSlider.new("VOLUME GENERALE", 0.0, 1.0, 0.05, master_volume, "%", 100.0, CwUITheme.HAZARD_YELLOW)
	sl_master.value_changed.connect(func(v: float) -> void:
		master_volume = v
		_apply_and_save_settings()
	)
	_settings_pages[0].add_child(sl_master)

	var sl_voice := CwWidgets.CwBarSlider.new("GUADAGNO VOCE CO-OP", 0.2, 2.0, 0.1, voice_gain, "%", 100.0, CwUITheme.VISOR_GREEN)
	sl_voice.value_changed.connect(func(v: float) -> void:
		voice_gain = v
		_apply_and_save_settings()
	)
	_settings_pages[0].add_child(sl_voice)

	var tg_mic := CwWidgets.CwToggleSwitch.new("MICROFONO ATTIVO (VOIP 3D)", mic_enabled, "ATTIVO", "MUTO")
	tg_mic.toggled.connect(func(on: bool) -> void:
		mic_enabled = on
		_apply_and_save_settings()
	)
	_settings_pages[0].add_child(tg_mic)

	# Page 1: GRAFICA
	var tg_fs := CwWidgets.CwToggleSwitch.new("SCHERMO INTERO", fullscreen_enabled, "FULLSCREEN", "FINESTRA")
	tg_fs.toggled.connect(func(on: bool) -> void:
		fullscreen_enabled = on
		_apply_and_save_settings()
	)
	_settings_pages[1].add_child(tg_fs)

	var tg_vsync := CwWidgets.CwToggleSwitch.new("SINCRONIA VERTICALE (VSYNC)", vsync_enabled, "ATTIVO", "OFF")
	tg_vsync.toggled.connect(func(on: bool) -> void:
		vsync_enabled = on
		_apply_and_save_settings()
	)
	_settings_pages[1].add_child(tg_vsync)

	var sl_fov := CwWidgets.CwBarSlider.new("CAMPO VISIVO (FOV)", 65.0, 105.0, 2.0, fov_deg, "°", 1.0, CwUITheme.RADIO_CYAN)
	sl_fov.value_changed.connect(func(v: float) -> void:
		fov_deg = v
		_apply_and_save_settings()
	)
	_settings_pages[1].add_child(sl_fov)

	var sl_out := CwWidgets.CwBarSlider.new("SPESSORE OUTLINE CEL", 0.5, 1.8, 0.1, outline_thickness, "px", 1.0, CwUITheme.HAZARD_YELLOW)
	sl_out.value_changed.connect(func(v: float) -> void:
		outline_thickness = v
		_apply_and_save_settings()
	)
	_settings_pages[1].add_child(sl_out)

	var tg_fog := CwWidgets.CwToggleSwitch.new("NEBBIA VOLUMETRICA SETTORI BUI", volumetric_fog_enabled, "ATTIVA", "DISATTIVA")
	tg_fog.toggled.connect(func(on: bool) -> void:
		volumetric_fog_enabled = on
		_apply_and_save_settings()
	)
	_settings_pages[1].add_child(tg_fog)

	# Page 2: COMANDI & HUD
	var sl_sens := CwWidgets.CwBarSlider.new("SENSIBILITÀ MOUSE", 0.3, 2.4, 0.1, mouse_sensitivity_mult, "x", 1.0, CwUITheme.SAFETY_ORANGE)
	sl_sens.value_changed.connect(func(v: float) -> void:
		mouse_sensitivity_mult = v
		_apply_and_save_settings()
	)
	_settings_pages[2].add_child(sl_sens)

	var tg_inv := CwWidgets.CwToggleSwitch.new("INVERTI ASSE Y VISUALE", invert_y, "INVERTITA", "NORMALE")
	tg_inv.toggled.connect(func(on: bool) -> void:
		invert_y = on
		_apply_and_save_settings()
	)
	_settings_pages[2].add_child(tg_inv)

	var tg_hud := CwWidgets.CwToggleSwitch.new("INTERFACCIA HUD IN PARTITA", hud_enabled, "VISIBILE", "NASCOSTA")
	tg_hud.toggled.connect(func(on: bool) -> void:
		hud_enabled = on
		_apply_and_save_settings()
	)
	_settings_pages[2].add_child(tg_hud)

	var back_btn := CwWidgets.CwActionCard.new("SALVA E TORNA INDIETRO", "APPLICA CONFIGURAZIONE IMMEDIATA", &"exit", CwUITheme.HAZARD_YELLOW, true)
	back_btn.position = Vector2(0.0, 384.0)
	back_btn.custom_minimum_size = Vector2(360.0, 56.0)
	back_btn.size = Vector2(360.0, 56.0)
	back_btn.pressed.connect(func() -> void:
		_save_settings()
		set_screen(_return_screen)
	)
	_settings_root.add_child(back_btn)


func _build_coop_panel() -> void:
	_coop_root = Control.new()
	_coop_root.name = "CoopPanel"
	_coop_root.set_anchors_preset(Control.PRESET_CENTER)
	_coop_root.offset_left = -335.0
	_coop_root.offset_top = -196.0
	_coop_root.offset_right = 335.0
	_coop_root.offset_bottom = 278.0
	_overlay_root.add_child(_coop_root)

	var main_vbox := VBoxContainer.new()
	main_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_vbox.add_theme_constant_override("separation", 10)
	_coop_root.add_child(main_vbox)

	# Top mode tabs: CREA STANZA (HOST) vs ENTRA IN STANZA (CLIENT)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 10)
	main_vbox.add_child(tab_bar)

	var coop_tab_names: PackedStringArray = ["1. CREA STANZA (HOST)", "2. ENTRA IN STANZA (AMICO)"]
	for i: int in range(coop_tab_names.size()):
		var tb := CwWidgets.CwTabButton.new(coop_tab_names[i])
		tb.custom_minimum_size = Vector2(330.0, 44.0)
		tb.is_active = (i == 0)
		var tab_idx: int = i
		tb.selected.connect(func() -> void:
			_switch_coop_tab(tab_idx)
		)
		tab_bar.add_child(tb)
		_coop_tabs.append(tb)

	# =========================
	# PAGE 0: CREA STANZA (HOST)
	# =========================
	_coop_host_page = VBoxContainer.new()
	_coop_host_page.add_theme_constant_override("separation", 10)
	main_vbox.add_child(_coop_host_page)

	# State A: Host Idle (not hosting yet)
	_host_idle_box = VBoxContainer.new()
	_host_idle_box.add_theme_constant_override("separation", 12)
	_coop_host_page.add_child(_host_idle_box)

	var intro_steps := _HostStepsPlate.new()
	_host_idle_box.add_child(intro_steps)

	var btn_open_room := CwWidgets.CwActionCard.new(
		"APRI STANZA CO-OP",
		"CREA LA PARTITA E GENERA SUBITO IL CODICE STANZA (2–4 GIOCATORI)",
		&"crew",
		CwUITheme.VISOR_GREEN,
		true
	)
	btn_open_room.custom_minimum_size = Vector2(670.0, 72.0)
	btn_open_room.pressed.connect(_start_coop_host)
	_host_idle_box.add_child(btn_open_room)

	var idle_tip_panel := _make_styled_panel(CwUITheme.STEEL_PANEL, CwUITheme.STEEL_LIGHT, 14, 10)
	var idle_tip_lbl := Label.new()
	idle_tip_lbl.text = "Case diverse (Iliad, Fastweb, TIM, 4G/5G): funziona SUBITO con il codice stanza ST-XXXXXX, senza aprire porte sul router!\nStesso Wi-Fi: il tuo amico può anche cliccare direttamente su 'ENTRA' nella scheda 'ENTRA IN STANZA'."
	idle_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	idle_tip_lbl.add_theme_font_override("font", CwUITheme.font_bold())
	idle_tip_lbl.add_theme_font_size_override("font_size", 12)
	idle_tip_lbl.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
	idle_tip_panel.add_child(idle_tip_lbl)
	_host_idle_box.add_child(idle_tip_panel)

	var btn_idle_back := CwWidgets.CwMiniButton.new("TORNA INDIETRO", CwUITheme.HAZARD_YELLOW, false, Vector2(670.0, 46.0), 14)
	btn_idle_back.pressed.connect(func() -> void:
		set_screen(_return_screen)
	)
	_host_idle_box.add_child(btn_idle_back)

	# State B: Host Active (room is open — show giant code + copy button + crew slots!)
	_host_active_box = VBoxContainer.new()
	_host_active_box.add_theme_constant_override("separation", 10)
	_host_active_box.visible = false
	_coop_host_page.add_child(_host_active_box)

	_coop_status_artist = _CoopStatusWidget.new()
	_host_active_box.add_child(_coop_status_artist)

	var code_card := _make_styled_panel(CwUITheme.STEEL_PANEL, CwUITheme.HAZARD_YELLOW, 16, 12)
	code_card.custom_minimum_size = Vector2(670.0, 162.0)
	_host_active_box.add_child(code_card)

	var code_vbox := VBoxContainer.new()
	code_vbox.add_theme_constant_override("separation", 8)
	code_card.add_child(code_vbox)

	# Header row inside code card: label + network pills + UPnP status
	var code_hdr := HBoxContainer.new()
	code_hdr.add_theme_constant_override("separation", 8)
	code_vbox.add_child(code_hdr)

	var code_title := Label.new()
	code_title.text = "CODICE STANZA:"
	code_title.add_theme_font_override("font", CwUITheme.font_black())
	code_title.add_theme_font_size_override("font_size", 13)
	code_title.add_theme_color_override("font_color", CwUITheme.PAPER_CREAM)
	code_hdr.add_child(code_title)

	_host_addr_pills_box = HBoxContainer.new()
	_host_addr_pills_box.add_theme_constant_override("separation", 6)
	_host_addr_pills_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_hdr.add_child(_host_addr_pills_box)

	_host_upnp_label = Label.new()
	_host_upnp_label.text = ""
	_host_upnp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_host_upnp_label.add_theme_font_override("font", CwUITheme.font_mono())
	_host_upnp_label.add_theme_font_size_override("font_size", 11)
	_host_upnp_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
	code_hdr.add_child(_host_upnp_label)

	# Giant code row: selectable LineEdit + chunky COPIA CODICE button
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 10)
	code_vbox.add_child(code_row)

	_host_code_field = LineEdit.new()
	_host_code_field.custom_minimum_size = Vector2(440.0, 54.0)
	_host_code_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host_code_field.editable = false
	_host_code_field.selecting_enabled = true
	_host_code_field.context_menu_enabled = true
	_host_code_field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_host_code_field.text = "ST-0000-0000"
	_style_code_display(_host_code_field)
	_host_code_field.focus_entered.connect(func() -> void:
		if is_instance_valid(_host_code_field):
			_host_code_field.call_deferred("select_all")
	)
	code_row.add_child(_host_code_field)

	_btn_copy_code = CwWidgets.CwMiniButton.new("COPIA CODICE", CwUITheme.SAFETY_ORANGE, true, Vector2(182.0, 54.0), 15)
	_btn_copy_code.pressed.connect(_copy_host_room_code)
	code_row.add_child(_btn_copy_code)

	# Sub-line: plain IP + contextual hint or green copy confirmation
	_host_code_sub_label = Label.new()
	_host_code_sub_label.text = ""
	_host_code_sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_host_code_sub_label.custom_minimum_size = Vector2(620.0, 34.0)
	_host_code_sub_label.add_theme_font_override("font", CwUITheme.font_bold())
	_host_code_sub_label.add_theme_font_size_override("font_size", 12)
	_host_code_sub_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
	code_vbox.add_child(_host_code_sub_label)

	_btn_host_enter_game = CwWidgets.CwActionCard.new(
		"ENTRA IN PARTITA",
		"INIZIA SUBITO A GIOCARE · I TUOI AMICI POSSONO ENTRARE ANCHE DOPO",
		&"play",
		CwUITheme.VISOR_GREEN,
		true
	)
	_btn_host_enter_game.custom_minimum_size = Vector2(670.0, 62.0)
	_btn_host_enter_game.pressed.connect(func() -> void:
		set_screen(Screen.IN_GAME)
		if is_instance_valid(_hud) and is_instance_valid(_host_code_field):
			_hud.show_event_banner("STANZA CO-OP ATTIVA", "CODICE: %s · PREMI ESC PER RIVEDERLO" % _host_code_field.text, CwUITheme.VISOR_GREEN, 3.0)
	)
	_host_active_box.add_child(_btn_host_enter_game)

	var host_bottom_row := HBoxContainer.new()
	host_bottom_row.add_theme_constant_override("separation", 12)
	_host_active_box.add_child(host_bottom_row)

	var btn_close_room := CwWidgets.CwMiniButton.new("CHIUDI STANZA", CwUITheme.ALERT_RED, false, Vector2(329.0, 44.0), 14)
	btn_close_room.pressed.connect(func() -> void:
		var slm: Node = get_tree().get_first_node_in_group("steam_lobby_manager") if get_tree() != null else null
		if slm != null and slm.has_method("leave_steam_lobby"):
			slm.call("leave_steam_lobby")
		if is_instance_valid(_network_manager):
			_network_manager.disconnect_network()
		_refresh_coop_ui()
	)
	host_bottom_row.add_child(btn_close_room)

	var btn_host_back := CwWidgets.CwMiniButton.new("TORNA INDIETRO", CwUITheme.HAZARD_YELLOW, false, Vector2(329.0, 44.0), 14)
	btn_host_back.pressed.connect(func() -> void:
		set_screen(_return_screen)
	)
	host_bottom_row.add_child(btn_host_back)

	# ============================
	# PAGE 1: ENTRA IN STANZA
	# ============================
	_coop_join_page = VBoxContainer.new()
	_coop_join_page.add_theme_constant_override("separation", 8)
	_coop_join_page.visible = false
	main_vbox.add_child(_coop_join_page)

	# State A: Already connected as client
	_join_connected_box = VBoxContainer.new()
	_join_connected_box.add_theme_constant_override("separation", 12)
	_join_connected_box.visible = false
	_coop_join_page.add_child(_join_connected_box)

	_client_status_artist = _CoopStatusWidget.new()
	_join_connected_box.add_child(_client_status_artist)

	var btn_client_resume := CwWidgets.CwActionCard.new(
		"TORNA IN PARTITA",
		"RIPRENDI IL TURNO CON LA TUA SQUADRA",
		&"play",
		CwUITheme.VISOR_GREEN,
		true
	)
	btn_client_resume.custom_minimum_size = Vector2(670.0, 66.0)
	btn_client_resume.pressed.connect(func() -> void:
		set_screen(Screen.IN_GAME)
	)
	_join_connected_box.add_child(btn_client_resume)

	var btn_client_leave := CwWidgets.CwMiniButton.new("DISCONNETTITI DALLA STANZA", CwUITheme.ALERT_RED, false, Vector2(670.0, 48.0), 14)
	btn_client_leave.pressed.connect(func() -> void:
		if is_instance_valid(_network_manager):
			_network_manager.disconnect_network()
		_set_join_feedback(&"neutral", "Disconnesso. Puoi inserire un altro codice stanza.")
		_refresh_coop_ui()
	)
	_join_connected_box.add_child(btn_client_leave)

	var btn_client_back := CwWidgets.CwMiniButton.new("TORNA INDIETRO", CwUITheme.HAZARD_YELLOW, false, Vector2(670.0, 46.0), 14)
	btn_client_back.pressed.connect(func() -> void:
		set_screen(_return_screen)
	)
	_join_connected_box.add_child(btn_client_back)

	# State B: Join Form (empty input + INCOLLA button + live status + LAN auto-discovery)
	_join_form_box = VBoxContainer.new()
	_join_form_box.add_theme_constant_override("separation", 8)
	_coop_join_page.add_child(_join_form_box)

	var join_card := _make_styled_panel(CwUITheme.STEEL_PANEL, CwUITheme.RADIO_CYAN, 14, 10)
	join_card.custom_minimum_size = Vector2(670.0, 102.0)
	_join_form_box.add_child(join_card)

	var join_card_vb := VBoxContainer.new()
	join_card_vb.add_theme_constant_override("separation", 8)
	join_card.add_child(join_card_vb)

	var join_lbl := Label.new()
	join_lbl.text = "1. INCOLLA IL CODICE STANZA (O L'IP) RICEVUTO DAL TUO AMICO:"
	join_lbl.add_theme_font_override("font", CwUITheme.font_black())
	join_lbl.add_theme_font_size_override("font_size", 12)
	join_lbl.add_theme_color_override("font_color", CwUITheme.PAPER_CREAM)
	join_card_vb.add_child(join_lbl)

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 10)
	join_card_vb.add_child(join_row)

	_join_code_input = LineEdit.new()
	_join_code_input.custom_minimum_size = Vector2(468.0, 48.0)
	_join_code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_join_code_input.text = ""
	_join_code_input.placeholder_text = "Es. ST-HK7M4P oppure 192.168.1.35"
	_join_code_input.clear_button_enabled = true
	_style_line_edit(_join_code_input)
	_join_code_input.text_submitted.connect(func(_new_txt: String) -> void:
		_on_join_connect_pressed()
	)
	_join_code_input.text_changed.connect(func(_new_txt: String) -> void:
		if _join_feedback_kind == &"error":
			_set_join_feedback(&"neutral", "Premi ENTRA NELLA PARTITA per collegarti.")
	)
	join_row.add_child(_join_code_input)

	_btn_paste_code = CwWidgets.CwMiniButton.new("INCOLLA", CwUITheme.HAZARD_YELLOW, true, Vector2(154.0, 48.0), 14)
	_btn_paste_code.pressed.connect(_paste_join_code)
	join_row.add_child(_btn_paste_code)

	# Feedback bar (neutral / connecting / success / error)
	_join_feedback_panel = _make_styled_panel(CwUITheme.STEEL_DARK, CwUITheme.STEEL_LIGHT, 12, 7)
	_join_feedback_panel.custom_minimum_size = Vector2(670.0, 36.0)
	_join_form_box.add_child(_join_feedback_panel)

	_join_feedback_label = Label.new()
	_join_feedback_label.text = "Chiedi al tuo amico di cliccare 'COPIA CODICE', poi premi 'INCOLLA' qui sopra."
	_join_feedback_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_join_feedback_label.add_theme_font_override("font", CwUITheme.font_bold())
	_join_feedback_label.add_theme_font_size_override("font_size", 12)
	_join_feedback_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
	_join_feedback_panel.add_child(_join_feedback_label)

	_btn_join_connect = CwWidgets.CwActionCard.new(
		"ENTRA NELLA PARTITA",
		"SI COLLEGA SUBITO ALLA STANZA DEL TUO AMICO",
		&"radio",
		CwUITheme.RADIO_CYAN,
		true
	)
	_btn_join_connect.custom_minimum_size = Vector2(670.0, 60.0)
	_btn_join_connect.pressed.connect(_on_join_connect_pressed)
	_join_form_box.add_child(_btn_join_connect)

	# Automatic LAN / Wi-Fi Lobby Discovery Panel
	var lan_card := _make_styled_panel(CwUITheme.STEEL_PANEL, CwUITheme.STEEL_LIGHT, 12, 8)
	lan_card.custom_minimum_size = Vector2(670.0, 124.0)
	_join_form_box.add_child(lan_card)

	var lan_vb := VBoxContainer.new()
	lan_vb.add_theme_constant_override("separation", 6)
	lan_card.add_child(lan_vb)

	var lan_hdr := Label.new()
	lan_hdr.text = "2. PARTITE APERTE SULLA TUA RETE WI-FI (ENTRA CON 1 CLIC):"
	lan_hdr.add_theme_font_override("font", CwUITheme.font_black())
	lan_hdr.add_theme_font_size_override("font_size", 12)
	lan_hdr.add_theme_color_override("font_color", CwUITheme.HAZARD_YELLOW)
	lan_vb.add_child(lan_hdr)

	_lan_lobbies_box = VBoxContainer.new()
	_lan_lobbies_box.add_theme_constant_override("separation", 6)
	lan_vb.add_child(_lan_lobbies_box)

	_lan_empty_label = Label.new()
	_lan_empty_label.text = "Ricerca automatica sul tuo Wi-Fi attiva... Se il tuo amico apre una stanza sullo stesso Wi-Fi, apparirà qui!"
	_lan_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lan_empty_label.add_theme_font_override("font", CwUITheme.font_bold())
	_lan_empty_label.add_theme_font_size_override("font_size", 12)
	_lan_empty_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
	_lan_lobbies_box.add_child(_lan_empty_label)

	var btn_join_back := CwWidgets.CwMiniButton.new("TORNA INDIETRO", CwUITheme.HAZARD_YELLOW, false, Vector2(670.0, 44.0), 14)
	btn_join_back.pressed.connect(func() -> void:
		if is_instance_valid(_network_manager) and _network_manager.is_client_connecting:
			_network_manager.disconnect_network()
		set_screen(_return_screen)
	)
	_join_form_box.add_child(btn_join_back)


func _make_styled_panel(bg: Color, border: Color, pad_h: int = 12, pad_v: int = 8) -> PanelContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _style_code_display(le: LineEdit, copied: bool = false) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CwUITheme.INK_BLACK
	sb.border_color = CwUITheme.VISOR_GREEN if copied else CwUITheme.HAZARD_YELLOW
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	le.add_theme_stylebox_override("normal", sb)
	le.add_theme_stylebox_override("read_only", sb)
	le.add_theme_stylebox_override("focus", sb)
	le.add_theme_font_override("font", CwUITheme.font_mono())
	le.add_theme_font_size_override("font_size", 25)
	le.add_theme_color_override("font_color", CwUITheme.VISOR_GREEN if copied else CwUITheme.HAZARD_YELLOW)
	le.add_theme_color_override("font_uneditable_color", CwUITheme.VISOR_GREEN if copied else CwUITheme.HAZARD_YELLOW)


func _style_line_edit(le: LineEdit) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CwUITheme.INK_BLACK
	sb.border_color = CwUITheme.STEEL_LIGHT
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	var sb_focus := sb.duplicate() as StyleBoxFlat
	sb_focus.border_color = CwUITheme.RADIO_CYAN
	le.add_theme_stylebox_override("normal", sb)
	le.add_theme_stylebox_override("focus", sb_focus)
	le.add_theme_font_override("font", CwUITheme.font_mono())
	le.add_theme_font_size_override("font_size", 17)
	le.add_theme_color_override("font_color", CwUITheme.PAPER_CREAM)
	le.add_theme_color_override("font_placeholder_color", CwUITheme.TEXT_MUTED)


func _switch_coop_tab(idx: int) -> void:
	_active_coop_tab = clampi(idx, 0, 1)
	for i: int in range(_coop_tabs.size()):
		_coop_tabs[i].is_active = (i == _active_coop_tab)
	if is_instance_valid(_coop_host_page):
		_coop_host_page.visible = (_active_coop_tab == 0)
	if is_instance_valid(_coop_join_page):
		_coop_join_page.visible = (_active_coop_tab == 1)
	_refresh_coop_ui()


func _start_coop_host() -> void:
	if not is_instance_valid(_network_manager):
		return
	_host_addr_user_picked = false
	_selected_host_addr_idx = 0
	var slm: Node = get_tree().get_first_node_in_group("steam_lobby_manager") if get_tree() != null else null
	if slm != null and bool(slm.get("is_steam_initialized")) and slm.has_method("create_steam_lobby"):
		slm.call("create_steam_lobby", 4, true)
	else:
		_network_manager.start_online_host()
	_refresh_coop_ui()


func _copy_host_room_code() -> void:
	if not is_instance_valid(_host_code_field):
		return
	var code: String = _host_code_field.text.strip_edges()
	if code.is_empty():
		return
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(code)
		if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD_PRIMARY):
			DisplayServer.clipboard_set_primary(code)
	_host_code_field.deselect()
	_style_code_display(_host_code_field, true)
	_copy_feedback_timer = 2.6
	if is_instance_valid(_btn_copy_code):
		_btn_copy_code.set_appearance("✓ COPIATO!", CwUITheme.VISOR_GREEN, true)
	if is_instance_valid(_host_code_sub_label):
		_host_code_sub_label.text = "✓ Codice %s copiato! Ora premi Ctrl+V su Discord o WhatsApp per inviarlo al tuo amico." % code
		_host_code_sub_label.add_theme_color_override("font_color", CwUITheme.VISOR_GREEN)


func _paste_join_code() -> void:
	if not is_instance_valid(_join_code_input):
		return
	var clip: String = ""
	if DisplayServer.get_name() != "headless":
		clip = DisplayServer.clipboard_get().strip_edges()
	if clip.is_empty():
		_set_join_feedback(&"warn", "Appunti vuoti! Chiedi al tuo amico di copiarti il codice ST-... e mandartelo.")
		return
	_join_code_input.text = clip
	_join_code_input.caret_column = clip.length()
	_paste_feedback_timer = 1.6
	if is_instance_valid(_btn_paste_code):
		_btn_paste_code.set_appearance("✓ INCOLLATO", CwUITheme.VISOR_GREEN, true)
	var decoded: Dictionary = SteamLobbyManager.decode_room_code(clip)
	if bool(decoded.get("valid", false)):
		if String(decoded.get("mode", "direct")) == "online":
			_set_join_feedback(&"success", "✓ Codice online %s pronto — Clicca 'ENTRA NELLA PARTITA'!" % String(decoded.get("room_code", "")))
		else:
			_set_join_feedback(&"success", "✓ Codice riconosciuto (%s:%d) — Clicca 'ENTRA NELLA PARTITA'!" % [String(decoded.get("ip", "")), int(decoded.get("port", NetworkManager.DEFAULT_PORT))])
	else:
		_set_join_feedback(&"error", String(decoded.get("error", "Codice non riconosciuto.")))


func _on_join_connect_pressed() -> void:
	if not is_instance_valid(_network_manager):
		return
	if _network_manager.is_client_connecting:
		_network_manager.disconnect_network()
		_set_join_feedback(&"neutral", "Connessione annullata.")
		_refresh_coop_ui()
		return
	var raw_txt: String = _join_code_input.text if is_instance_valid(_join_code_input) else ""
	var decoded: Dictionary = SteamLobbyManager.decode_room_code(raw_txt)
	if not bool(decoded.get("valid", false)):
		_set_join_feedback(&"error", String(decoded.get("error", "Inserisci un codice stanza valido.")))
		if is_instance_valid(_join_code_input):
			_join_code_input.grab_focus()
		return
	if String(decoded.get("mode", "direct")) == "online":
		var rc: String = String(decoded.get("room_code", ""))
		_set_join_feedback(&"connecting", "Ingresso nella stanza %s" % rc)
		_network_manager.join_from_decoded(decoded)
		_refresh_coop_ui()
	else:
		var ip: String = String(decoded.get("ip", ""))
		var port: int = int(decoded.get("port", NetworkManager.DEFAULT_PORT))
		_connect_to_target(ip, port)


func _connect_to_target(ip: String, port: int) -> void:
	if not is_instance_valid(_network_manager):
		return
	_save_network_target_cfg(ip, port)
	_set_join_feedback(&"connecting", "Connessione in corso a %s:%d" % [ip, port])
	_network_manager.start_client(ip, port)
	_refresh_coop_ui()


func _set_join_feedback(kind: StringName, text: String) -> void:
	_join_feedback_kind = kind
	_join_feedback_base_text = text
	if not is_instance_valid(_join_feedback_label) or not is_instance_valid(_join_feedback_panel):
		return
	var txt_col: Color = CwUITheme.TEXT_MUTED
	var border_col: Color = CwUITheme.STEEL_LIGHT
	var bg_col: Color = CwUITheme.STEEL_DARK
	match kind:
		&"connecting":
			txt_col = CwUITheme.RADIO_CYAN
			border_col = CwUITheme.RADIO_CYAN
		&"success":
			txt_col = CwUITheme.VISOR_GREEN
			border_col = CwUITheme.VISOR_GREEN
		&"warn":
			txt_col = CwUITheme.HAZARD_YELLOW
			border_col = CwUITheme.HAZARD_YELLOW
		&"error":
			txt_col = CwUITheme.PAPER_CREAM
			border_col = CwUITheme.ALERT_RED
			bg_col = Color("#3A121C")
	_join_feedback_label.text = text
	_join_feedback_label.add_theme_color_override("font_color", txt_col)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_col
	sb.border_color = border_col
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	_join_feedback_panel.add_theme_stylebox_override("panel", sb)


func _refresh_coop_ui() -> void:
	var is_host: bool = is_instance_valid(_network_manager) and _network_manager.mode == NetworkManager.Mode.HOST
	var is_client_conn: bool = is_instance_valid(_network_manager) and _network_manager.mode == NetworkManager.Mode.CLIENT and _network_manager.is_client_connected
	var is_connecting: bool = is_instance_valid(_network_manager) and _network_manager.mode == NetworkManager.Mode.CLIENT and _network_manager.is_client_connecting

	if is_instance_valid(_host_idle_box):
		_host_idle_box.visible = not is_host
	if is_instance_valid(_host_active_box):
		_host_active_box.visible = is_host
	if is_instance_valid(_join_connected_box):
		_join_connected_box.visible = is_client_conn
	if is_instance_valid(_join_form_box):
		_join_form_box.visible = not is_client_conn

	if is_instance_valid(_btn_host_enter_game):
		_btn_host_enter_game.title_text = "TORNA IN PARTITA" if _return_screen == Screen.PAUSED else "ENTRA IN PARTITA"
		_btn_host_enter_game.queue_redraw()

	if is_instance_valid(_btn_join_connect):
		if is_connecting:
			_btn_join_connect.title_text = "ANNULLA CONNESSIONE"
			_btn_join_connect.subtitle_text = "INTERROMPI IL TENTATIVO IN CORSO"
			_btn_join_connect.accent_color = CwUITheme.SAFETY_ORANGE
		else:
			_btn_join_connect.title_text = "ENTRA NELLA PARTITA"
			_btn_join_connect.subtitle_text = "SI COLLEGA SUBITO ALLA STANZA DEL TUO AMICO"
			_btn_join_connect.accent_color = CwUITheme.RADIO_CYAN
		_btn_join_connect.queue_redraw()

	if is_host:
		_refresh_host_code_box()
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.queue_redraw()
	if is_instance_valid(_client_status_artist):
		_client_status_artist.queue_redraw()


func _refresh_host_code_box() -> void:
	if not is_instance_valid(_network_manager):
		return

	if _network_manager.is_using_online_peer:
		if is_instance_valid(_host_addr_pills_box):
			for ch: Node in _host_addr_pills_box.get_children():
				ch.queue_free()
			var cloud_pill := CwWidgets.CwMiniButton.new("INTERNET & WI-FI ✓", CwUITheme.VISOR_GREEN, false, Vector2(142.0, 28.0), 11)
			cloud_pill.is_selected = true
			_host_addr_pills_box.add_child(cloud_pill)

			var lan_off_pill := CwWidgets.CwMiniButton.new("SOLO LAN OFFLINE", CwUITheme.STEEL_LIGHT, false, Vector2(132.0, 28.0), 11)
			lan_off_pill.is_selected = false
			lan_off_pill.pressed.connect(func() -> void:
				_host_addr_user_picked = false
				_selected_host_addr_idx = 0
				_copy_feedback_timer = 0.0
				_network_manager.start_host(NetworkManager.DEFAULT_PORT)
				_refresh_coop_ui()
			)
			_host_addr_pills_box.add_child(lan_off_pill)

		var t_stat: String = _network_manager.online_transport_text
		if is_instance_valid(_host_upnp_label):
			_host_upnp_label.text = t_stat if not t_stat.is_empty() else ("CLOUD PRONTO ✓" if _network_manager.online_relay_ready else "CLOUD...")
			var stat_col: Color = CwUITheme.VISOR_GREEN if (_network_manager.online_relay_ready or t_stat.contains("✓")) else CwUITheme.HAZARD_YELLOW
			_host_upnp_label.add_theme_color_override("font_color", stat_col)

		var code_online: String = _network_manager.online_room_code if _network_manager.online_relay_ready else "CONNESSIONE..."
		if is_instance_valid(_host_code_field):
			_host_code_field.text = code_online
			if _copy_feedback_timer <= 0.0:
				_style_code_display(_host_code_field, false)

		if is_instance_valid(_host_code_sub_label) and _copy_feedback_timer <= 0.0:
			if _network_manager.online_relay_ready:
				_host_code_sub_label.text = "Stanza online attiva (%s) — Funziona su Internet (Iliad/Fastweb/TIM/4G) e Wi-Fi senza aprire porte!" % code_online
				_host_code_sub_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)
			else:
				_host_code_sub_label.text = "Collegamento al server Cloud in corso... tra 1 secondo il codice sarà pronto."
				_host_code_sub_label.add_theme_color_override("font_color", CwUITheme.HAZARD_YELLOW)

		if is_instance_valid(_btn_copy_code) and _copy_feedback_timer <= 0.0:
			_btn_copy_code.set_appearance("COPIA CODICE", CwUITheme.SAFETY_ORANGE, true)
		return

	_host_addr_options = _network_manager.get_host_address_options()
	if _host_addr_options.is_empty():
		return
	if not _host_addr_user_picked:
		_selected_host_addr_idx = 0
	else:
		_selected_host_addr_idx = clampi(_selected_host_addr_idx, 0, _host_addr_options.size() - 1)

	# Rebuild compact network-type pills (WI-FI / VPN / INTERNET)
	if is_instance_valid(_host_addr_pills_box):
		for ch: Node in _host_addr_pills_box.get_children():
			ch.queue_free()
		for i: int in range(_host_addr_options.size()):
			var opt: Dictionary = _host_addr_options[i]
			var tag: StringName = opt.get("tag", &"lan") as StringName
			var short_lbl: String = "WI-FI"
			var pill_col: Color = CwUITheme.RADIO_CYAN
			match tag:
				&"upnp":
					short_lbl = "INTERNET ✓"
					pill_col = CwUITheme.VISOR_GREEN
				&"vpn":
					short_lbl = "VPN"
					pill_col = CwUITheme.VISOR_GREEN
				&"lan":
					short_lbl = "WI-FI / LAN"
					pill_col = CwUITheme.RADIO_CYAN
				&"public":
					short_lbl = "INTERNET"
					pill_col = CwUITheme.HAZARD_YELLOW
				_:
					short_lbl = "LOCALE"
					pill_col = CwUITheme.TEXT_MUTED
			var pill := CwWidgets.CwMiniButton.new(short_lbl, pill_col, false, Vector2(96.0, 28.0), 11)
			pill.is_selected = (i == _selected_host_addr_idx)
			var pick_i: int = i
			pill.pressed.connect(func() -> void:
				_host_addr_user_picked = true
				_selected_host_addr_idx = pick_i
				_copy_feedback_timer = 0.0
				_refresh_host_code_box()
			)
			_host_addr_pills_box.add_child(pill)

		var back_cloud := CwWidgets.CwMiniButton.new("TORNA CLOUD", CwUITheme.VISOR_GREEN, false, Vector2(104.0, 28.0), 11)
		back_cloud.pressed.connect(func() -> void:
			_copy_feedback_timer = 0.0
			_network_manager.start_online_host()
			_refresh_coop_ui()
		)
		_host_addr_pills_box.add_child(back_cloud)

	if is_instance_valid(_host_upnp_label):
		match _network_manager.upnp_status:
			&"searching":
				_host_upnp_label.text = "UPnP..."
				_host_upnp_label.add_theme_color_override("font_color", CwUITheme.HAZARD_YELLOW)
			&"mapped":
				_host_upnp_label.text = "UPnP OK ✓"
				_host_upnp_label.add_theme_color_override("font_color", CwUITheme.VISOR_GREEN)
			_:
				_host_upnp_label.text = ""

	var chosen: Dictionary = _host_addr_options[_selected_host_addr_idx]
	var chosen_ip: String = String(chosen.get("ip", NetworkManager.DEFAULT_JOIN_IP))
	var chosen_hint: String = String(chosen.get("hint", ""))
	var code: String = SteamLobbyManager.encode_room_code(chosen_ip, _network_manager.listen_port)

	if is_instance_valid(_host_code_field):
		_host_code_field.text = code
		if _copy_feedback_timer <= 0.0:
			_style_code_display(_host_code_field, false)

	if is_instance_valid(_host_code_sub_label) and _copy_feedback_timer <= 0.0:
		_host_code_sub_label.text = "IP diretto: %s · Porta %d — %s" % [chosen_ip, _network_manager.listen_port, chosen_hint]
		_host_code_sub_label.add_theme_color_override("font_color", CwUITheme.TEXT_MUTED)

	if is_instance_valid(_btn_copy_code) and _copy_feedback_timer <= 0.0:
		_btn_copy_code.set_appearance("COPIA CODICE", CwUITheme.SAFETY_ORANGE, true)


func _rebuild_lan_lobbies_ui(lobbies: Array[Dictionary]) -> void:
	if not is_instance_valid(_lan_lobbies_box):
		return
	for ch: Node in _lan_lobbies_box.get_children():
		if ch != _lan_empty_label:
			ch.queue_free()
	if lobbies.is_empty():
		if is_instance_valid(_lan_empty_label):
			_lan_empty_label.visible = true
		return
	if is_instance_valid(_lan_empty_label):
		_lan_empty_label.visible = false
	var shown: int = mini(lobbies.size(), 2)
	for i: int in range(shown):
		var card := CwWidgets.CwLanLobbyCard.new(lobbies[i])
		card.join_clicked.connect(func(ip: String, port: int, room_code: String) -> void:
			if not room_code.is_empty():
				if is_instance_valid(_join_code_input):
					_join_code_input.text = room_code
				var dec: Dictionary = SteamLobbyManager.decode_room_code(room_code)
				if bool(dec.get("valid", false)):
					_set_join_feedback(&"connecting", "Ingresso nella stanza %s" % room_code)
					_network_manager.join_from_decoded(dec)
					_refresh_coop_ui()
					return
			if is_instance_valid(_join_code_input):
				_join_code_input.text = SteamLobbyManager.encode_room_code(ip, port)
			_connect_to_target(ip, port)
		)
		_lan_lobbies_box.add_child(card)


func _switch_settings_tab(idx: int) -> void:
	_active_settings_tab = clampi(idx, 0, _settings_pages.size() - 1)
	for i: int in range(_settings_tabs.size()):
		_settings_tabs[i].is_active = (i == _active_settings_tab)
		_settings_pages[i].visible = (i == _active_settings_tab)


func _setup_menu_camera() -> void:
	if not is_instance_valid(_main_scene) or is_instance_valid(_menu_cam):
		return
	_menu_cam = Camera3D.new()
	_menu_cam.name = "MenuCamera3D"
	_menu_cam.fov = fov_deg
	_menu_cam.set_cull_mask_value(2, false)
	_menu_cam.position = Vector3(-2.6, 2.35, 4.8)

	var quad := MeshInstance3D.new()
	quad.name = "OutlinePostQuad"
	quad.position = Vector3(0.0, 0.0, -0.5)
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	quad.extra_cull_margin = 16384.0
	quad.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	var qm := QuadMesh.new()
	qm.size = Vector2(2.0, 2.0)
	qm.flip_faces = true
	var om := ShaderMaterial.new()
	om.shader = OUTLINE_SHADER
	om.set_shader_parameter("outline_thickness", outline_thickness)
	om.set_shader_parameter("depth_threshold", 0.052)
	om.set_shader_parameter("normal_threshold", 0.34)
	om.set_shader_parameter("outline_opacity", 0.66)
	om.set_shader_parameter("ink_brightness", 0.08)
	qm.material = om
	quad.mesh = qm
	_menu_cam.add_child(quad)
	_main_scene.add_child(_menu_cam)
	_menu_cam.look_at(Vector3(1.2, 1.15, -1.2), Vector3.UP)


func set_screen(next_scr: Screen) -> void:
	current_screen = next_scr
	var show_menu: bool = (current_screen != Screen.IN_GAME)

	if is_instance_valid(_backdrop_rect):
		_backdrop_rect.visible = show_menu
	if is_instance_valid(_overlay_root):
		_overlay_root.visible = show_menu
	if is_instance_valid(_hud):
		_hud.visible = (current_screen == Screen.IN_GAME) and hud_enabled

	if is_instance_valid(_main_menu_box):
		_main_menu_box.visible = (current_screen == Screen.MAIN_MENU)
	if is_instance_valid(_suit_picker):
		_suit_picker.visible = (current_screen == Screen.MAIN_MENU)
	if is_instance_valid(_pause_box):
		_pause_box.visible = (current_screen == Screen.PAUSED)
	if is_instance_valid(_settings_root):
		_settings_root.visible = (current_screen == Screen.SETTINGS)
	if is_instance_valid(_coop_root):
		_coop_root.visible = (current_screen == Screen.COOP_PANEL)
	if is_instance_valid(_network_manager):
		if current_screen == Screen.COOP_PANEL:
			_network_manager.start_lan_discovery()
		else:
			_network_manager.stop_lan_discovery()
	if is_instance_valid(_canvas_artist):
		_canvas_artist.queue_redraw()
	if current_screen == Screen.COOP_PANEL:
		_refresh_coop_ui()

	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.set_ui_input_blocked(show_menu)
		local_pc.set_preferred_suit_color(preferred_suit_slot)
		if is_instance_valid(local_pc.camera):
			local_pc.camera.current = (current_screen != Screen.MAIN_MENU)

	if is_instance_valid(_menu_cam):
		_menu_cam.current = (current_screen == Screen.MAIN_MENU)

	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if show_menu else Input.MOUSE_MODE_CAPTURED


func start_solo_play() -> void:
	set_screen(Screen.IN_GAME)
	if is_instance_valid(_hud):
		_hud.show_event_banner("TURNO AVVIATO — BUONA FORTUNA", "TROVA LA TURBINA E COLLEGALA AL GENERATORE", CwUITheme.HAZARD_YELLOW, 2.8)


func open_settings(return_to: Screen) -> void:
	_return_screen = return_to
	set_screen(Screen.SETTINGS)


func open_coop_panel(return_to: Screen, preferred_tab: int = -1) -> void:
	_return_screen = return_to
	var target_tab: int = preferred_tab
	if target_tab < 0:
		if is_instance_valid(_network_manager) and _network_manager.mode == NetworkManager.Mode.CLIENT:
			target_tab = 1
		else:
			target_tab = 0
	_switch_coop_tab(target_tab)
	if is_instance_valid(_network_manager):
		_rebuild_lan_lobbies_ui(_network_manager.get_discovered_lan_lobbies())
	set_screen(Screen.COOP_PANEL)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_cursor"):
		if current_screen == Screen.IN_GAME:
			set_screen(Screen.PAUSED)
			_play_ui_click(false)
			get_viewport().set_input_as_handled()
		elif current_screen == Screen.PAUSED:
			set_screen(Screen.IN_GAME)
			_play_ui_click(true)
			get_viewport().set_input_as_handled()
		elif current_screen == Screen.SETTINGS or current_screen == Screen.COOP_PANEL:
			set_screen(_return_screen)
			_play_ui_click(true)
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_clock += delta
	if current_screen == Screen.MAIN_MENU and is_instance_valid(_menu_cam):
		_menu_cam.position = Vector3(-2.6 + sin(_clock * 0.24) * 0.65, 2.35 + cos(_clock * 0.18) * 0.18, 4.75 + cos(_clock * 0.22) * 0.45)
		_menu_cam.look_at(Vector3(1.1, 1.12, -1.2), Vector3.UP)

	if _copy_feedback_timer > 0.0:
		_copy_feedback_timer -= delta
		if _copy_feedback_timer <= 0.0:
			_refresh_host_code_box()

	if _paste_feedback_timer > 0.0:
		_paste_feedback_timer -= delta
		if _paste_feedback_timer <= 0.0 and is_instance_valid(_btn_paste_code):
			_btn_paste_code.set_appearance("INCOLLA", CwUITheme.HAZARD_YELLOW, true)

	if _join_feedback_kind == &"connecting" and is_instance_valid(_join_feedback_label):
		var dots: int = (int(_clock * 3.0) % 3) + 1
		_join_feedback_label.text = "● %s%s" % [_join_feedback_base_text, ".".repeat(dots)]


func _on_suit_selected(slot_idx: int) -> void:
	preferred_suit_slot = slot_idx
	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.set_preferred_suit_color(slot_idx)
	_save_settings()


func _on_network_mode_changed(_new_mode: int) -> void:
	_refresh_coop_ui()


func _on_crew_roster_changed(_slots: Array[bool]) -> void:
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.queue_redraw()
	if is_instance_valid(_client_status_artist):
		_client_status_artist.queue_redraw()


func _on_connection_status_changed(state: StringName, message: String) -> void:
	match state:
		&"hosting":
			_refresh_coop_ui()
		&"connecting":
			_set_join_feedback(&"connecting", message)
			_refresh_coop_ui()
		&"connected":
			_set_join_feedback(&"success", message)
			_refresh_coop_ui()
			if current_screen == Screen.COOP_PANEL:
				set_screen(Screen.IN_GAME)
			if is_instance_valid(_hud):
				_hud.show_event_banner("CONNESSO ALLA SQUADRA!", message, CwUITheme.VISOR_GREEN, 3.0)
		&"failed":
			_set_join_feedback(&"error", "✕ %s" % message)
			_refresh_coop_ui()
			if current_screen == Screen.IN_GAME and is_instance_valid(_hud):
				_hud.show_event_banner("CONNESSIONE FALLITA", message, CwUITheme.ALERT_RED, 3.5)
		&"disconnected":
			_set_join_feedback(&"warn", message)
			_refresh_coop_ui()
			if current_screen == Screen.IN_GAME and is_instance_valid(_hud):
				_hud.show_event_banner("DISCONNESSO DALLA STANZA", message, CwUITheme.SAFETY_ORANGE, 3.2)
		_:
			_refresh_coop_ui()


func _on_lan_lobbies_updated(lobbies: Array[Dictionary]) -> void:
	_rebuild_lan_lobbies_ui(lobbies)


func _on_host_addresses_updated() -> void:
	if is_instance_valid(_network_manager) and _network_manager.mode == NetworkManager.Mode.HOST:
		_refresh_host_code_box()


func _play_ui_hover() -> void:
	if is_instance_valid(_ui_audio) and is_inside_tree():
		_ui_audio.stream = DiegeticAudioSynth.get_ui_hover_tick()
		_ui_audio.play()


func _play_ui_click(is_back: bool = false) -> void:
	if is_instance_valid(_ui_audio) and is_inside_tree():
		_ui_audio.stream = DiegeticAudioSynth.get_ui_confirm_clack(is_back)
		_ui_audio.play()


func _apply_and_save_settings() -> void:
	_apply_settings_to_runtime()
	_save_settings()


func _apply_settings_to_runtime() -> void:
	var master_idx: int = AudioServer.get_bus_index(&"Master")
	if master_idx >= 0:
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(maxf(master_volume, 0.001)))
		AudioServer.set_bus_mute(master_idx, master_volume <= 0.01)

	if is_instance_valid(_voice_manager):
		_voice_manager.mic_enabled = mic_enabled

	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen_enabled else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync_enabled else DisplayServer.VSYNC_DISABLED)

	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.mouse_sensitivity = 0.0022 * mouse_sensitivity_mult
		local_pc.invert_look_y = invert_y
		local_pc.set_preferred_suit_color(preferred_suit_slot)
		if is_instance_valid(local_pc.camera):
			local_pc.camera.fov = fov_deg
		if is_instance_valid(local_pc.outline_quad) and local_pc.outline_quad.mesh is QuadMesh:
			var qm := local_pc.outline_quad.mesh as QuadMesh
			if qm.material is ShaderMaterial:
				(qm.material as ShaderMaterial).set_shader_parameter("outline_thickness", outline_thickness)

	if is_instance_valid(_menu_cam):
		_menu_cam.fov = fov_deg

	if is_instance_valid(_main_scene):
		var we: Node = _main_scene.get_node_or_null("WorldEnvironment")
		if we is WorldEnvironment and (we as WorldEnvironment).environment != null:
			(we as WorldEnvironment).environment.volumetric_fog_enabled = volumetric_fog_enabled

	if is_instance_valid(_hud):
		_hud.visible = (current_screen == Screen.IN_GAME) and hud_enabled


func _save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "voice_gain", voice_gain)
	cfg.set_value("audio", "mic_enabled", mic_enabled)
	cfg.set_value("graphics", "fullscreen", fullscreen_enabled)
	cfg.set_value("graphics", "vsync", vsync_enabled)
	cfg.set_value("graphics", "fov", fov_deg)
	cfg.set_value("graphics", "volumetric_fog", volumetric_fog_enabled)
	cfg.set_value("graphics", "outline_thickness", outline_thickness)
	cfg.set_value("controls", "mouse_sens", mouse_sensitivity_mult)
	cfg.set_value("controls", "invert_y", invert_y)
	cfg.set_value("controls", "hud_enabled", hud_enabled)
	cfg.set_value("profile", "suit_slot", preferred_suit_slot)
	cfg.save(SETTINGS_PATH)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	master_volume = float(cfg.get_value("audio", "master_volume", master_volume))
	voice_gain = float(cfg.get_value("audio", "voice_gain", voice_gain))
	mic_enabled = bool(cfg.get_value("audio", "mic_enabled", mic_enabled))
	fullscreen_enabled = bool(cfg.get_value("graphics", "fullscreen", fullscreen_enabled))
	vsync_enabled = bool(cfg.get_value("graphics", "vsync", vsync_enabled))
	fov_deg = float(cfg.get_value("graphics", "fov", fov_deg))
	volumetric_fog_enabled = bool(cfg.get_value("graphics", "volumetric_fog", volumetric_fog_enabled))
	outline_thickness = float(cfg.get_value("graphics", "outline_thickness", outline_thickness))
	mouse_sensitivity_mult = float(cfg.get_value("controls", "mouse_sens", mouse_sensitivity_mult))
	invert_y = bool(cfg.get_value("controls", "invert_y", invert_y))
	hud_enabled = bool(cfg.get_value("controls", "hud_enabled", hud_enabled))
	preferred_suit_slot = clampi(int(cfg.get_value("profile", "suit_slot", preferred_suit_slot)), 0, 3)


func _save_network_target_cfg(ip: String, port: int) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("network", "join_ip", ip)
	cfg.set_value("network", "port", port)
	cfg.save(NetworkManager.USER_CFG_PATH)


func _get_local_player() -> PlayerController:
	if not is_instance_valid(_players_root):
		return null
	for ch: Node in _players_root.get_children():
		if ch is PlayerController and (ch as PlayerController).is_local_player:
			return ch as PlayerController
	return null
