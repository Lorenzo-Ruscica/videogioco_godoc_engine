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
var _ip_input: LineEdit = null
var _port_input: LineEdit = null
var _coop_status_artist: _CoopStatusWidget = null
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
			_draw_center_frame("FREQUENZA SQUADRA CO-OP", "ENET MULTIPLAYER (2–4 GIOCATORI · HOST AUTHORITATIVE)", CwUITheme.RADIO_CYAN, Vector2(660.0, 490.0))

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
		custom_minimum_size = Vector2(560.0, 82.0)

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size - Vector2(4.0, 4.0))
		CwUITheme.draw_chamfer_plate(self, r, CwUITheme.STEEL_PANEL, CwUITheme.INK_BLACK, 2.6, 8.0, Vector2(3.0, 3.0), Color(0, 0, 0, 0), false)
		var mode_str: String = "SOLO (OFFLINE)"
		var mode_col: Color = CwUITheme.HAZARD_YELLOW
		if is_instance_valid(network_manager):
			if network_manager.mode == NetworkManager.Mode.HOST:
				mode_str = "HOST ATTIVO · PORTA %d" % network_manager.listen_port
				mode_col = CwUITheme.VISOR_GREEN
			elif network_manager.mode == NetworkManager.Mode.CLIENT:
				mode_str = "CONNESSO A %s:%d" % [network_manager.target_ip, network_manager.listen_port]
				mode_col = CwUITheme.RADIO_CYAN
		draw_string(CwUITheme.font_black(), Vector2(14.0, 24.0), "STATO RETE: %s" % mode_str, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 28.0, 13, mode_col)

		var occ := [true, false, false, false]
		if is_instance_valid(network_manager):
			occ = [false, false, false, false]
			for pv: Variant in network_manager.peer_slots.keys():
				var s: int = int(network_manager.peer_slots[pv])
				if s >= 0 and s < 4:
					occ[s] = true

		var slot_w: float = (r.size.x - 46.0) / 4.0
		for i: int in range(4):
			var sr := Rect2(14.0 + float(i) * (slot_w + 6.0), 34.0, slot_w, 36.0)
			var active: bool = occ[i]
			CwUITheme.draw_chamfer_plate(self, sr, CwUITheme.STEEL_DARK if active else CwUITheme.INK_BLACK, PlayerController.CREW_COLORS[i] if active else CwUITheme.STEEL_LIGHT, 2.0, 5.0, Vector2.ZERO, Color(0, 0, 0, 0), false)
			CwUITheme.draw_vector_icon(self, &"helmet", sr.position + Vector2(18.0, 18.0), 9.0, PlayerController.CREW_COLORS[i] if active else CwUITheme.STEEL_LIGHT, CwUITheme.INK_BLACK)
			draw_string(CwUITheme.font_mono(), Vector2(sr.position.x + 32.0, sr.position.y + 22.0), "SLOT %d %s" % [i + 1, "ON" if active else "--"], HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 36.0, 10, CwUITheme.PAPER_CREAM if active else CwUITheme.TEXT_MUTED)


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
	if is_instance_valid(_network_manager):
		if not _network_manager.mode_changed.is_connected(_on_network_mode_changed):
			_network_manager.mode_changed.connect(_on_network_mode_changed)
		if not _network_manager.crew_roster_changed.is_connected(_on_crew_roster_changed):
			_network_manager.crew_roster_changed.connect(_on_crew_roster_changed)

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

	var c_host := CwWidgets.CwActionCard.new("OSPITA CO-OP (HOST)", "APRI STAZIONE ENET FINO A 4 GIOCATORI", &"crew", CwUITheme.VISOR_GREEN, false)
	c_host.pressed.connect(func() -> void:
		open_coop_panel(Screen.MAIN_MENU)
	)
	_main_menu_box.add_child(c_host)

	var c_join := CwWidgets.CwActionCard.new("UNISCITI A SQUADRA", "CONNETTITI VIA IP ALL'IMPIANTO DEL TEAM", &"radio", CwUITheme.RADIO_CYAN, false)
	c_join.pressed.connect(func() -> void:
		open_coop_panel(Screen.MAIN_MENU)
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

	var c_coop := CwWidgets.CwActionCard.new("CO-OP & SQUADRA", "STATO ENET, HOST O CONNESSIONE CLIENT", &"crew", CwUITheme.RADIO_CYAN, false)
	c_coop.pressed.connect(func() -> void:
		open_coop_panel(Screen.PAUSED)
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
	_coop_root.offset_left = -300.0
	_coop_root.offset_top = -156.0
	_coop_root.offset_right = 300.0
	_coop_root.offset_bottom = 240.0
	_overlay_root.add_child(_coop_root)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(600.0, 390.0)
	vbox.add_theme_constant_override("separation", 10)
	_coop_root.add_child(vbox)

	_coop_status_artist = _CoopStatusWidget.new()
	vbox.add_child(_coop_status_artist)

	var addr_row := HBoxContainer.new()
	addr_row.add_theme_constant_override("separation", 12)
	vbox.add_child(addr_row)

	_ip_input = LineEdit.new()
	_ip_input.custom_minimum_size = Vector2(360.0, 44.0)
	_ip_input.text = _network_manager.target_ip if is_instance_valid(_network_manager) else "127.0.0.1"
	_ip_input.placeholder_text = "IP O CODICE STANZA (es. ST-7F000001-1E61)"
	_style_line_edit(_ip_input)
	addr_row.add_child(_ip_input)

	_port_input = LineEdit.new()
	_port_input.custom_minimum_size = Vector2(185.0, 44.0)
	_port_input.text = str(_network_manager.listen_port if is_instance_valid(_network_manager) else 7777)
	_port_input.placeholder_text = "PORTA (7777)"
	_style_line_edit(_port_input)
	addr_row.add_child(_port_input)

	var btn_host := CwWidgets.CwActionCard.new("CREA LOBBY / AVVIA HOST", "STEAM P2P O ENET · CONDIVIDE MAPPA E VOCE 3D", &"crew", CwUITheme.VISOR_GREEN, true)
	btn_host.pressed.connect(func() -> void:
		if is_instance_valid(_network_manager):
			var p: int = clampi(int(_port_input.text), 1024, 65535)
			_network_manager.listen_port = p
			var slm: Node = get_tree().get_first_node_in_group("steam_lobby_manager") if get_tree() != null else null
			if slm != null and slm.has_method("create_steam_lobby"):
				slm.call("create_steam_lobby", 4, true)
			else:
				_network_manager.start_host(p)
			set_screen(Screen.IN_GAME)
			if is_instance_valid(_hud):
				var r_code: String = SteamLobbyManager.encode_room_code(_network_manager.target_ip, p)
				_hud.show_event_banner("LOBBY CO-OP ATTIVA", "PORTA %d · CODICE: %s" % [p, r_code], CwUITheme.VISOR_GREEN, 3.2)
	)
	vbox.add_child(btn_host)

	var btn_join := CwWidgets.CwActionCard.new("UNISCITI TRAMITE IP O CODICE", "ACCETTA 127.0.0.1, LAN O CODICE ST-...", &"radio", CwUITheme.RADIO_CYAN, false)
	btn_join.pressed.connect(func() -> void:
		if is_instance_valid(_network_manager):
			var decoded: Dictionary = SteamLobbyManager.decode_room_code(_ip_input.text)
			var ip: String = String(decoded.get("ip", "127.0.0.1"))
			var p: int = int(decoded.get("port", clampi(int(_port_input.text), 1024, 65535)))
			if _ip_input.text.strip_edges().find(":") == -1 and not _ip_input.text.strip_edges().to_upper().begins_with("ST-"):
				p = clampi(int(_port_input.text), 1024, 65535)
			_save_network_target_cfg(ip, p)
			_network_manager.start_client(ip, p)
			set_screen(Screen.IN_GAME)
			if is_instance_valid(_hud):
				_hud.show_event_banner("CONNESSIONE IN CORSO...", "%s:%d" % [ip, p], CwUITheme.RADIO_CYAN, 2.5)
	)
	vbox.add_child(btn_join)

	var btn_invite := CwWidgets.CwActionCard.new("INVITA AMICI / COPIA CODICE STANZA", "APRE OVERLAY STEAM O COPIA CODICE RAPIDO", &"bolt", CwUITheme.SAFETY_ORANGE, false)
	btn_invite.pressed.connect(func() -> void:
		var slm: Node = get_tree().get_first_node_in_group("steam_lobby_manager") if get_tree() != null else null
		if slm != null and slm.has_method("open_invite_overlay"):
			slm.call("open_invite_overlay")
		if is_instance_valid(_coop_status_artist):
			_coop_status_artist.queue_redraw()
	)
	vbox.add_child(btn_invite)

	var btn_back := CwWidgets.CwActionCard.new("TORNA INDIETRO", "CHIUDI PANNELLO RETE", &"exit", CwUITheme.HAZARD_YELLOW, false)
	btn_back.pressed.connect(func() -> void:
		set_screen(_return_screen)
	)
	vbox.add_child(btn_back)


func _style_line_edit(le: LineEdit) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CwUITheme.STEEL_PANEL
	sb.border_color = CwUITheme.INK_BLACK
	sb.set_border_width_all(3)
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	var sb_focus := sb.duplicate() as StyleBoxFlat
	sb_focus.border_color = CwUITheme.HAZARD_YELLOW
	le.add_theme_stylebox_override("normal", sb)
	le.add_theme_stylebox_override("focus", sb_focus)
	le.add_theme_font_override("font", CwUITheme.font_mono())
	le.add_theme_font_size_override("font_size", 15)
	le.add_theme_color_override("font_color", CwUITheme.PAPER_CREAM)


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
	if is_instance_valid(_canvas_artist):
		_canvas_artist.queue_redraw()
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.queue_redraw()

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


func open_coop_panel(return_to: Screen) -> void:
	_return_screen = return_to
	if is_instance_valid(_ip_input) and is_instance_valid(_network_manager):
		_ip_input.text = _network_manager.target_ip
		_port_input.text = str(_network_manager.listen_port)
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


func _on_suit_selected(slot_idx: int) -> void:
	preferred_suit_slot = slot_idx
	var local_pc: PlayerController = _get_local_player()
	if is_instance_valid(local_pc):
		local_pc.set_preferred_suit_color(slot_idx)
	_save_settings()


func _on_network_mode_changed(_new_mode: int) -> void:
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.queue_redraw()


func _on_crew_roster_changed(_slots: Array[bool]) -> void:
	if is_instance_valid(_coop_status_artist):
		_coop_status_artist.queue_redraw()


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
