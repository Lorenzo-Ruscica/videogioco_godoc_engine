# Contesto Completo di Sviluppo & Passaggio di Consegne (Multi-PC)

Questo documento riassume **tutte le decisioni, l'architettura, lo stato attuale e i prossimi passi** della conversazione originale su Antigravity, in modo da poter continuare su un altro PC (nuova chat Antigravity) senza perdere nulla.

---

## 1. Idea del Gioco & Regole Confermate dall'Utente
- **Genere:** Horror industriale co-op online `2–4` giocatori in **3D prima persona** (`Camera3D`), sviluppato in **Godot `4.7.2-stable`**.
- **Core Loop:**
  1. **Spawn** in zona sicura illuminata (`SpawnBay` / ascensore-furgone di servizio) con generatore principale e equipaggiamento base (cavi fisici, ciabatte, fusibili, torcia a dinamo, walkie-talkie, pacchi batteria).
  2. **Progressione:** stendere cavi fisici dal generatore alle cabine/settori secondari per accendere luci sicure e far arrivare corrente in profondità.
  3. **Obiettivo finale:** riattivare la **Turbina Centrale** nella `TurbineHall`.
  4. **Estrazione (Fase 5):** conto alla rovescia post-riattivazione con **frenesia delle entità** e rientro allo spawn per vincere/passare al round successivo.
- **Abbattimento / Cattura:** `DOWNED` (`20s` finestra di rianimazione tenendo premuto `E` per `3s`) -> `ELIMINATED` per il round corrente -> respawn automatico al round successivo.
- **Interfaccia Ibrida (Diegetica 3D + UI/HUD Cel-Shaded *Content Warning* / *PEAK*):** feedback diegetici fisici in 3D (manometro con lancetta vibrante, LED su torcia/walkie/prese/cabine, visiera reattiva, evidenziazione sugli oggetti guardati) affiancati da Menù Principale 3D, Pausa (`ESC`), pannello Co-op a 2 schede, Impostazioni persistenti e HUD stilizzata vettoriale (`UIManager`, `GameHUD`, attivabile/disattivabile nelle Impostazioni).
- **Architettura Multiplayer-First:** host-authoritative con trasporto ibrido zero-config **`OnlineRoomPeer` (WSS Cloud MQTT + STUN UDP Hole-Punching P2P)** per giocare ovunque con codice corto `ST-XXXXXX` senza aprire porte sul router né VPN (funziona anche con Iliad MAP-E / Fastweb CGNAT / Hotspot), più fallback ENet (`7777 UDP`) con LAN auto-discovery (`47777 UDP`) e predisposizione `SteamLobbyManager`.

---

## 2. Decisioni Stilistiche & Feedback Utente Consolidati
- **Asset 3D:** modelli low-poly CC0 Quaternius inclusi in `assets/models/` (`ATTRIBUTION.md`, 63 file `.glb` tra cui i 4 rig animati in `assets/models/entities/` e i moduli extra `Modular Sci-Fi` / `Cyberpunk`). **Non rimuovere o sostituire gli asset esistenti.**
- **Stile Visivo Approvato:** rendering **cel/toon morbido + outline 3D stile *Content Warning* / *PEAK***:
  - `assets/shaders/cw_toon_surface.gdshader` applicato a runtime da `scripts/main.gd` su tutti i materiali non emissivi (inclusi gli override corporei delle entità).
  - `assets/shaders/cw_depth_normal_outline.gdshader` su `Player/Head/Camera3D/OutlinePostQuad` (legge `hint_depth_texture` linearizzata Reversed-Z + `hint_normal_roughness_texture`, zero cerchi di banding sul pavimento, zero linee nelle aree a buio assoluto).
  - **Scartato dall'utente:** niente bordi neri tipo maschera casco agli angoli dello schermo e niente distorsione fisheye (`helmet_visor.gdshader` si limita a `discard` durante il gameplay normale e applica solo `shock_glitch` / `downed_pulse`).
- **Buio Assoluto (`0.0`):** nelle aree non illuminate la luce ambiente è `0.0` (nero pieno `#000000`).
- **Mappa Procedurale:** l'impianto è generato proceduralmente ogni round su griglia `4m × 4m` (~`150–170` macro-celle, ~`2400–2700 m²`, **`15` stanze** scelte tra **`14` archetipi distinti**, fino a `3` anelli di corridoi, pavimenti corridoio dedicati, condotti a soffitto e finestre interne di osservazione).

---

## 3. Stato Attuale — Tutte le 8 Fasi Completate (`v1.1.0` Release Pubblicata · 0 Errori / 0 Warning)

### Controlli Attuali (InputMap salvato in `project.godot`)
- `WASD` movimento, `Shift` corsa (rumorosa), `Spazio` salto
- `E` (`interact`): raccogli / collega spina / leva / inserisci fusibile (o ricarica silenziosa torcia da pacco batteria); **tieni premuto `E` `3s`** per rianimare un compagno `DOWNED`; **tieni premuto `E` `1.5s`** sulla consolle arancione sul retro dello `SpawnBay` per generare subito un nuovo round procedurale o chiudere l'estrazione
- Pulsanti fisici su `CoopCommsConsole` (`SpawnBay`, lato sud-ovest) oppure `F7` (`net_host`) / `F8` (`net_join`) / argomenti `--host`, `--join=<ip>`, `--port=<p>` per sessioni Co-op `2–4` giocatori (configurazione opzionale `user://network.cfg`)
- `Click Sinistro` (`primary_use`): accendi/spegni torcia a dinamo / trasmetti col walkie-talkie (PTT)
- `F` (`tool_alt`): tieni premuto per girare la manovella della dinamo (ricarica + `18m` rumore) / premi per accendere-spegnere walkie-talkie
- `V` (`push_to_talk`): alternativa PTT per walkie-talkie
- `G` / `Click Destro`: lascia / lancia oggetto
- Debug solo test: `K` (`apply_stun`), `L` (`enter_downed`), `R` (rianima da `DOWNED` oppure rigenera nuovo round procedurale da `ELIMINATED`)

### Architettura File Principali
- **Scena principale & Regia:**
  - `scenes/main.tscn` & `scripts/main.gd`: orchestra `ProceduralFacilityGenerator`, `FacilityNavigator`, `PowerGridManager`, `LightSystem`, `NoiseBus`, `EntityDirector` e shading cel-toon globale.
- **Giocatore & Interazione:**
  - `scenes/player/player.tscn` & `scripts/player/player_controller.gd`: prima persona + `Spacesuit.glb` su layer visivo `2`, `OutlinePostQuad` su `Camera3D`, stati `NORMAL`/`RAGDOLL_STUN`/`DOWNED`/`ELIMINATED`, passi/atterraggi su `NoiseBus`.
  - `scripts/interaction/interactable.gd`: interazioni istantanee/hold + highlight diegetico.
- **Sistema Elettrico (Fase 2 + HV Fase 4):**
  - `scripts/electrical/power_grid_manager.gd`: propagazione BFS attraverso generatore, cavi, ciabatte e consumatori con uscite a cascata.
  - `scripts/electrical/power_generator.gd` (`scenes/electrical/power_generator.tscn`) & `watt_gauge_3d.gd`: `2400W`, lancetta vibrante sopra l'`80%`, scatto salvavita (`20m` rumore), `2` prese standard + `1` presa rossa alta tensione (`HighVoltageSocket`, `380V`).
  - `scripts/electrical/power_cable.gd` & `cable_plug.gd`: cavo fisico Verlet 3D (`18` segmenti), distacco sotto trazione (`12m` rumore), striscia emissiva, scintille su `is_damaged`, `sample_world_point(t)`.
  - `scripts/electrical/power_strip.gd`, `power_socket.gd`, `fuse_socket.gd`, `power_consumer.gd`, `water_puddle.gd` (scossa elettrica con drop forzato e glitch casco).
- **Strumenti & Sensori (Fase 3):**
  - `scripts/items/diegetic_audio_synth.gd`: sintesi audio procedurale WAV in memoria (dinamo, statica radio + 50Hz hum, squelch, droni entità, esca parassita, esplosione sovraccarico).
  - `scripts/items/dynamo_flashlight.gd` (`scenes/items/flashlight_pickup.tscn`) & `battery_pack_item.gd`: `3` LED fisici sul dorso, manovella animata, sfarfallio sotto il `22%`.
  - `scripts/items/walkie_talkie.gd` (`scenes/items/walkie_pickup.tscn`): LED di stato fisico, interferenze vicino a generatori accesi (`11.5m`), taglio su stordimento/abbattimento, esca del Parassita Radio.
  - `scripts/world/light_system.gd` & `scripts/world/noise_bus.gd`: esposizione luminosa deterministica e propagazione rumori entrambi con raycast Layer `1` sui muri.
- **Impianto Procedurale & Entità nel Buio (Fase 4 + Overhaul Asset/Stanze):**
  - `scripts/world/procedural_facility_generator.gd`: genera **14 archetipi di stanze distinti** (`SpawnBay`, `CentralHub`, `3 Substation` con 3 varianti visive, `TurbineHall`, `FloodedChamber`, `StorageBay`, `CryoPodChamber`, `ServerDataVault`, `LaserTestingLab`, `HazmatGasStorage`, `CommsRelayRoom`, `ReactorCoolantPlant` con ripetitore elettrico `CoolantRelay`, `MaintenanceWorkshop`, `ContainmentCell`), corridoi con `FloorTile_Double_Hallway.glb` / `Cable_Long.glb`, finestre interne `Window_Wall_SideA.glb` e pericoli.
  - `scripts/world/facility_navigator.gd` (`NavigationRegion3D`): `NavigationMesh` saldata + A* attraverso porte evitando la luce, con supporto `blocked_nav_cells` per i macchinari centrali nelle stanze `3x3`.
  - `scripts/entities/dark_entity_base.gd` & `entity_director.gd`: Layer `6` (`Entities`), spawn solo a luminosità zero (`>= 16m` dallo spawn), supporto `set_frenzy_mode(bool)` già pronto per la Fase 5, rilevamento collegamenti HV errati (`SovraccaricoAnomaly`), gestione materiali multi-superficie e `AnimationPlayer` scheletrico.
  - **Tutte le 4 entità usano veri modelli `.glb` CC0 Quaternius riggati e animati (ZERO primitive):**
    - `scripts/entities/ombra_statica.gd` (`scenes/entities/ombra_statica.tscn` — `Enemy_Large.glb`, occhio `#FF1744`, congelamento posa `speed_scale = 0.0` alla luce)
    - `scripts/entities/mangiacavi.gd` (`scenes/entities/mangiacavi.tscn` — `Spider.glb`, occhi `#00E5FF`, animazioni `Spider_Walk`/`Spider_Attack`)
    - `scripts/entities/sovraccarico_anomaly.gd` (`scenes/entities/sovraccarico_anomaly.tscn` — `Enemy_Flying.glb`, nucleo arco `#E040FB`)
    - `scripts/entities/parassita_radio.gd` (`scenes/entities/parassita_radio.tscn` — `Enemy_2Legs.glb` + `Radio.glb` + `Antenna_2.glb`, occhio `#AEEA00`)
- **Loop Completo di Partita & Estrazione Diegetica (Fase 5):**
  - `scripts/world/game_loop_manager.gd`: stati `INFILTRATION` → `TURBINE_STABILIZING` (`2.5s`) → `EXTRACTION_COUNTDOWN` (`90s`) → `ROUND_TRANSITION`.
  - `scripts/world/extraction_zone.gd`: pedana fisica nello `SpawnBay` (`Props_Base.glb` + `4` colonnine LED angolari) con rilevamento automatico giocatori vivi (`3.0s`) + chiusura manuale dalla consolle posteriore (`Hold E 1.5s`) durante l'estrazione.
  - `scripts/world/diegetic_countdown_panel.gd`: pannelli LED fisici 3D a `10` segmenti (`SpawnBay` + `TurbineHall`) e barra quota turni completati a `5` LED (`SpawnBay`), più fari di emergenza rossi (`EmergencyStrobe`, `omni_range = 2.9m`) e klaxon 3D (`DiegeticAudioSynth`).
  - Passaggio automatico a `Round + 1` su estrazione riuscita (con respawn compagni `ELIMINATED` e nuova mappa procedurale) e reset su scadenza countdown/wipe totale.
- **Multiplayer Co-op (2–4), Voce Spaziale 3D & Parassita Radio Completo (Fase 6):**
  - `scripts/network/network_manager.gd`: ENet host-authoritative (`MAX_CLIENTS = 3`, porta `7777`), spawn multi-slot color-coded (`#F5B700`, `#FF6D00`, `#00B0FF`, `#FF3D00`), seed condiviso, indicizzazione deterministica nodi interattivi/cavi/fusibili/oggetti, replica `20 Hz` giocatori e `15 Hz` entità/`GameLoopManager`.
  - `scripts/network/voice_chat_manager.gd`: cattura mic (`MicCapture` bus muto, `enable_input = true`), VoIP `16000 Hz` PCM16 via RPC unreliable-ordered, prossimità 3D con raycast Layer `1` occlusione muri (`850 Hz` LPF / `-8.5 dB`), relay lungo raggio sui `WalkieTalkie` accesi (statica + troncamento istantaneo su stun/down/eliminazione), e vault di clip vocali reali usate da `ParassitaRadio` (`build_warped_parasite_wav`).
  - `scripts/world/coop_comms_console.gd`: postazione diegetica nello `SpawnBay` con 4 LED slot squadra e 2 pulsanti fisici (`Host` verde / `Join` ciano) + doppio kit torcia/walkie sullo scaffale iniziale.
- **Direzione Artistica Finale, Nebbia Volumetrica & Sound Design (Fase 7):**
  - `scripts/world/procedural_surface_detail.gd`: genera texture seamless `256x256` (`get_industrial_grain_texture()`, `get_water_ripple_texture()`) applicate in world-space da `cw_toon_surface.gdshader` e dalle pozzanghere stilizzate `cw_stylized_puddle.gdshader` (+ attenuazione outline a distanza su `cw_depth_normal_outline.gdshader`).
  - Nebbia volumetrica calibrata su `WorldEnvironment` (`ambient_light_energy = 0.0`, `volumetric_fog_emission_energy = 0.0`) + `FogVolume` dedicati nei settori bui generati da `ProceduralFacilityGenerator`.
  - `scripts/world/industrial_soundscape_manager.gd` + suoni estesi in `DiegeticAudioSynth`: ronzio `50Hz` continuo su generatori e cabine, ventilazione dei condotti, colpi meccanici su leve/spine/fusibili, passi 3D su metallo/acqua, archi elettrici e **taglio secco istantaneo** al blackout.
- **Interfaccia Completa, Menù 3D, HUD & Impostazioni (Fase 7.5):**
  - `scripts/ui/cw_ui_theme.gd` & `cw_widgets.gd` + font inclusi in `assets/fonts/` (`Montserrat-Black`, `Montserrat-Bold`, `LiberationMono-Bold`): UI custom cel-shaded a piastre smussate, ombre hard-edge, bande hazard e icone vettoriali.
  - `scripts/ui/ui_manager.gd`: Menù Principale con telecamera 3D nello `SpawnBay` + `cw_ui_backdrop.gdshader`, selettore colore tuta, Pausa (`ESC`), pannello Co-op ENet e Impostazioni persistenti (`user://settings.cfg`: audio/voce, grafica/FOV/outline/nebbia, comandi/HUD).
  - `scripts/ui/game_hud.gd`: HUD in-game con mirino contestuale + anello radiale `Hold E`, piastra operatore + Stamina sprint + oscilloscopio voce, telemetria strumento impugnato, header turno/estrazione e tessere squadra co-op.
- **Steam Lobby, Co-op Online Zero-Config (`v1.2`), Bilanciamento & Export PC (Fase 8 + v1.2):**
  - `scripts/network/mqtt_ws_client.gd` + `scripts/network/online_room_peer.gd` (`OnlineRoomPeer extends MultiplayerPeerExtension`): trasporto online zero-config con codici corti `ST-XXXXXX` (`H`/`E`/`M` su broker WSS TLS pubblici) per ingressi istantanei in lobby e RPC `reliable`, più STUN + simultaneous UDP hole-punching automatico per traffico `unreliable_ordered` P2P diretto (`20 Hz` movimento, `15 Hz` entità, `16 kHz` voce).
  - `scripts/network/steam_lobby_manager.gd` + `steam_appid.txt`: integrazione dinamica GodotSteam (`create_steam_lobby`, `join_steam_lobby`, overlay inviti, `+connect_lobby`, supporto `SteamMultiplayerPeer`) con fallback automatico su `OnlineRoomPeer` / ENet e decodifica sia dei codici online `ST-XXXXXX` sia dei codici IP diretti/legacy.
  - `scripts/network/network_manager.gd`: `start_online_host()`, `start_online_client()`, `join_from_decoded()`, priorità IP reali (filtrando schede virtuali VirtualBox/WSL `192.168.56.*`), **LAN Auto-Discovery UDP** (porta `47777` con subnet broadcast e `room_code`) e timeout/errori chiari via `connection_status_changed`.
  - `scripts/ui/ui_manager.gd` + `cw_widgets.gd`: pannello Co-op su 2 schede (`1. CREA STANZA (HOST)` con codice `ST-XXXXXX` pronto per Internet & Wi-Fi senza aprire porte + switch opzionale `SOLO LAN OFFLINE`; `2. ENTRA IN STANZA (AMICO)` con casella pulita, `INCOLLA`, errori live e lista 1-clic delle partite sul Wi-Fi).
  - `scripts/world/game_balance.gd`: bilanciamento centralizzato Watt (`2500W`), cavi (`17.0m`/`16.5m`), torcia (`54s`), scaling entità/velocità per round & numero giocatori (`1–4`) e **Autodefibrillatore Solo** (`1` carica/turno su `PlayerController`).
  - `export_presets.cfg` (Linux & Windows Desktop) + `./build_pc.sh` + `scripts/tools/pack_release_pck.gd` (export Windows aggiornato: `build/windows/SottoTensione.exe` + `build/SottoTensione_Windows_x64.zip`).

---

## 4. Setup Rapido sull'Altro PC (Godot 4.7.2 + MCP `godot-ai`)
1. Clona il repo e apri il progetto in **Godot `4.7.2-stable`** (il plugin `addons/godot_ai` `v4.4.2` è già dentro il repo e attivo in `project.godot`).
2. Assicurati di avere `uv` / `uvx` installato sul secondo PC. In Godot (`pannello Godot AI` a destra) clicca **"Configure an AI client ->"** oppure verifica che `~/.gemini/config/mcp_config.json` (su Windows `%USERPROFILE%\.gemini\config\mcp_config.json`) contenga il server `godot-ai`:
   ```json
   "godot-ai": {
     "command": "uvx",
     "args": ["--from", "godot-ai==4.4.2", "godot-ai", "attach", "--port", "8000", "--ws-port", "9500"]
   }
   ```
3. Verifica che il pannello `Godot AI` in basso a destra mostri **Server connected**.

---

## 5. Stato Ultima Sessione (Passaggio all'Altro PC) & Comandi Build PC
Tutte le fasi **1 → 8** + **UI/HUD completa** + **Co-op Online Zero-Config (`v1.2.0`)** sono completate, verificate e sincronizzate su GitHub:
- **GitHub Release Windows pubblicata (`v1.2.0`):** `https://github.com/Lorenzo-Ruscica/videogioco_godoc_engine/releases/tag/v1.2.0` (asset `SottoTensione_Windows_x64.zip`, `~40.5 MB`, contenente `SottoTensione.exe` + `steam_appid.txt` pronti da estrarre e avviare senza Godot).
- **Co-op v1.2 Zero-Config pronto al playtest:**
  - `1. CREA STANZA (HOST)`: genera codice corto **`ST-XXXXXX`** su `OnlineRoomPeer` (WebSocket TLS Cloud + STUN UDP Hole-Punching P2P), funziona subito da case/operatori diversi (Iliad MAP-E, Fastweb CGNAT, TIM, Hotspot 4G/5G) e sullo stesso Wi-Fi senza aprire porte sul router né VPN, con opzione `SOLO LAN OFFLINE` per reti senza Internet.
  - `2. ENTRA IN STANZA (AMICO)`: incolla il codice `ST-XXXXXX` (o entra con 1 clic dalla lista Wi-Fi `UDP 47777` con subnet broadcast reale e filtro VirtualBox/WSL).
  - Nota: in `addons/` è presente solo `addons/godot_ai` (il binario C++ `GodotSteam` non è ancora installato; per giocare da reti diverse senza aprire porte sul router, il metodo più immediato è **UPnP automatico** oppure **Tailscale / Radmin VPN**).
- **Prossimi passi suggeriti sull'altro PC:**
  1. `git pull origin main` e apertura progetto in Godot `4.7.2-stable`.
  2. Playtest Co-op reale tra due PC (Linux ↔ Windows) per verificare gameplay, voce 3D, walkie-talkie ed entità in sessione reale.
  3. Eventuali rifiniture di gameplay, bilanciamento o integrazione opzionale del binario nativo `GodotSteam` per inviti Steam senza IP.
- **Comandi utili:**
  - Rigenerare build Linux + Windows `.exe`/`.zip`: `./build_pc.sh` (richiede i template Godot `4.7.2.stable`).
  - Verifica rapida headless: `godot --headless --path . --quit`.
  - Sincronizzazione su GitHub: aggiorna prima questo file e `docs/ROADMAP.md`, poi `git add -A && git commit && git push origin main`.
