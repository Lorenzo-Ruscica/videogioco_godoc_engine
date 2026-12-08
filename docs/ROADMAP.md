# Roadmap di Sviluppo — Industrial Co-op Horror (Godot 4.7.2 3D)

## Scelte di Design Confermate
- **Visuale:** Prima persona (`Camera3D`), con corpo/tuta isolante, casco color-coded e visiera LED su layer visivo separato per i compagni e le telecamere esterne.
- **Cattura / Abbattimento:** Il giocatore entra in stato `DOWNED` con finestra di rianimazione (20s, tenendo premuto `E` per 3s); allo scadere diventa `ELIMINATED` per il round corrente e rivive all'inizio del round successivo.
- **Interfaccia Ibrida (Diegetica 3D + UI/HUD Cel-Shaded *Content Warning* / *PEAK*):** feedback fisici 3D (LED, manometri analogici, visiere, highlight emissivi) integrati con Menù Principale 3D, Pausa (`ESC`), pannello Co-op a 2 schede, Impostazioni persistenti e HUD stilizzata (`UIManager`, `GameHUD`, attivabile/disattivabile nelle Impostazioni).
- **Architettura Multiplayer-First:** Logica host-authoritative pronta per rete locale ENet (Fase 6) e Steam Lobby / P2P (Fase 8).

---

## Fasi di Sviluppo

### Fase 1 — Setup 3D, Controller Prima Persona, Interazione Fisica, Stati & Palestra Test `[x] Completata`
- Conversione progetto a 3D, layer fisici (`Environment`, `Player`, `Interactable`, `Props`, `Hazards`, `Entities`) e mappatura input.
- Controller prima persona (`PlayerController`): movimento, sprint, salto, head-bob, `InteractionRay` e `HandSocket`.
- Sistema di interazione fisica (`Interactable`, `PickupItem`, `IndustrialLever`) con evidenziazione diegetica e feedback su LED/luci 3D.
- Stati giocatore (`NORMAL`, `RAGDOLL_STUN`, `DOWNED`, `ELIMINATED`) con drop forzato, finestra di rianimazione e respawn di round.
- Palestra industriale 3D modulare (`scenes/main.tscn`) con asset CC0 Quaternius, buio assoluto (`0.0` ambient), torcia base attivabile e filtro visiera casco stile cartoon / *R.E.P.O.* (`helmet_visor.gdshader`).

### Fase 2 — Sistema Elettrico, Cavi Fisici & Pericoli Ambientali `[x] Completata`
- `PowerGridManager`: grafo logico di alimentazione (BFS), consumo in Watt, sfarfallio oltre soglia critica (`80%+`), scatto salvavita oltre il massimo e riarmo manuale.
- `PowerGenerator` con manometro analogico 3D diegetico (`WattGauge3D` con lancetta vibrante in zona rossa e LED verdi/ambra/rossi) e leva salvavita.
- Cavi fisici 3D (`PowerCable` + `CablePlug`) con lunghezza limitata, collisione ambientale, tensione e disconnessione automatica sotto trazione eccessiva; resa visiva spento vs acceso con striscia emissiva e scintille su cavo danneggiato.
- `PowerStrip` (ciabatta mobile 1 ingresso / 3 uscite), `FuseSocket` (porta-fusibile su cabina secondaria) e `WaterPuddle` (pozzanghera d'acqua: cavo danneggiato acceso + acqua = scossa elettrica, `RAGDOLL_STUN` con glitch sul casco e drop forzato).
- **Stile grafico 3D cel-shaded + outline** stile *Content Warning* / *PEAK* (`cw_toon_surface.gdshader` + `cw_depth_normal_outline.gdshader`) e **Generatore Procedurale Multi-Settore** (`ProceduralFacilityGenerator`: `SpawnBay`, `CentralHub`, 3 `Substation` con uscite a cascata, `StorageBay`, `FloodedChamber`, `TurbineHall`, corridoi ad anello e nuovo layout/seed ad ogni round).

### Fase 3 — Strumenti Diegetici & Sensori Luce/Rumore `[x] Completata`
- Torcia a dinamo 3D (`DynamoFlashlight`) con `3` LED diegetici fisici sul dorso (verde/ambra/rosso lampeggiante), manovella fisica animata (`F`), ricarica rumorosa (`18m`), sfarfallio sotto il `22%` e ricarica silenziosa opzionale tramite `BatteryPackItem`.
- Walkie-talkie 3D (`WalkieTalkie`) con LED di stato fisico (standby verde, TX verde acceso, RX ciano, interferenza ambra), statica procedurale vicino ai generatori attivi (`11.5m`, taglio secco al blackout), PTT (`LMB` / `V`), toggle alimentazione (`F`) e taglio immediato della trasmissione su stun/downed/eliminazione.
- `LightSystem` deterministico (distanza + cono spotlight + occlusione raycast Layer 1) e `NoiseBus` spaziale con attenuazione attraverso i muri collegato a passi/atterraggi, manovella dinamo, walkie-talkie, leve, strappo cavi, salvavita e lancio oggetti.

### Fase 4 — Entità & AI nel Buio `[x] Completata`
- `FacilityNavigator` (`NavigationRegion3D` con `NavigationMesh` saldata sui moduli, supporto `blocked_nav_cells` per macchinari centrali `3x3` e pathfinder A* attraverso porte e corridoi bui) e spawn/movimento delle entità su Layer `6` (`Entities`) limitato a zone a luminosità zero.
- **Entità con modelli 3D `.glb` CC0 Quaternius riggati e animati (ZERO primitive):**
  - **Ombra Statica** (`OmbraStatica` — `Enemy_Large.glb`, occhio rosso `#FF1744`): pattuglia e caccia al buio con animazioni `Idle`/`Walk`/`Run`/`Attack`, si congela istantaneamente a metà passo se illuminata e manda `DOWNED` i giocatori al buio.
  - **Mangiacavi** (`Mangiacavi` — `Spider.glb`, occhi ciano `#00E5FF`): fugge dai giocatori e dalla luce con `Spider_Walk`, punta a cavi/prese al buio e li scollega con `Spider_Attack` danneggiando l'isolamento con scintille.
  - **Sovraccarico** (`SovraccaricoAnomaly` — `Enemy_Flying.glb`, arco `#E040FB`): anomalia elettrica ad alta tensione generata da collegamenti errati (`HighVoltageSocket` `380V` su ciabatte/utenze standard o loop uscita-uscita) che viaggia lungo il cavo fino a esplodere al terminale con stun ad area.
  - **Parassita Radio** (`ParassitaRadio` — `Enemy_2Legs.glb` + `Radio.glb` + `Antenna_2.glb`, occhio `#AEEA00`): intercetta i suoni e trasmette esche vocali sintetiche sia dal buio sia dentro i walkie-talkie attivi, fuggendo se illuminato.
- **Overhaul Generatore Procedurale (14 archetipi di stanze):** `SpawnBay`, `CentralHub`, `3 Substation` (3 sotto-varianti visive), `TurbineHall`, `FloodedChamber`, `StorageBay`, `CryoPodChamber`, `ServerDataVault`, `LaserTestingLab`, `HazmatGasStorage`, `CommsRelayRoom`, `ReactorCoolantPlant` (con ripetitore `CoolantRelay`), `MaintenanceWorkshop`, `ContainmentCell`, più corridoi con pavimenti/condotti dedicati e finestre interne di osservazione (`Window_Wall_SideA.glb`).

### Fase 5 — Loop Completo di Partita & Impianto Industriale `[x] Completata`
- Mappa modulare completa su 14 archetipi procedurali: `SpawnBay` → `CentralHub` → `3 Substation` / settori con zone allagate → `TurbineHall` con `MainTurbine` (`1100W`, fusibile + leva + alta tensione).
- `GameLoopManager` (`scripts/world/game_loop_manager.gd`): stabilizzazione turbina (`2.5s`), blocco online (`locked_online = true`) con rotore animato e ronzio industriale 3D, attivazione conto alla rovescia (`90s`) con **frenesia entità** (`frenzy_mode = true` + `2` rinforzi nel buio), lampeggianti di emergenza rossi (`omni_range = 2.9m`, compatibili col buio zero), colonne conto alla rovescia 3D a `10` LED (`DiegeticCountdownPanel`) in `SpawnBay` e `TurbineHall`, barra diegetica turni completati a `5` LED, allarme acustico 3D (`NoiseBus`) ed estrazione fisica su pedana (`ExtractionZone`, hold `3.0s`) o consolle posteriore, passaggio automatico al round successivo con rigenerazione mappa e respawn dei giocatori eliminati, oltre a blackout di sconfitta allo scadere del timer o wipe totale.

### Fase 6 — Multiplayer Co-op (2–4), Voce Spaziale 3D & Parassita Radio Completo `[x] Completata`
- `NetworkManager` (`scripts/network/network_manager.gd`): ENet host-authoritative (`2–4` giocatori: `MAX_CLIENTS = 3`), seed procedurale condiviso (`load_round_with_seed`), indicizzazione deterministica nodi interattivi/cavi/prese/fusibili, sync snapshot `20 Hz` giocatori + `15 Hz` entità/`GameLoopManager`, argomenti CLI (`--host`, `--join=<ip>`, `--port=<p>`), configurazione `user://network.cfg`, tasti rapidi `F7` Host / `F8` Join e postazione radio diegetica 3D `CoopCommsConsole` nello `SpawnBay` (4 LED slot squadra + tasti fisici Host Verde / Join Ciano).
- Tute isolanti color-coded (`#F5B700` Giallo, `#FF6D00` Arancione, `#00B0FF` Azzurro, `#FF3D00` Rosso), visibilità separata (`layers = 2` locale invisibile alla propria camera, `layers = 1` remoto con cel-shading/outline e animazioni `Spacesuit.glb`) e visiera LED reattiva alla voce live (`voice_level`).
- `VoiceChatManager` (`scripts/network/voice_chat_manager.gd`): cattura microfono su bus mutato `"MicCapture"` (`AudioEffectCapture`, `enable_input = true` in `project.godot`), stream `16000 Hz` PCM16 via RPC unreliable-ordered, riproduzione prossimità 3D su bus dedicati con occlusione fisica raycast Layer `1` (`850 Hz` low-pass e `-8.5 dB` attraverso muri/porte), più ritrasmissione a lunga distanza sui `WalkieTalkie` accesi (statica dei generatori e taglio secco istantaneo allo stun/downed/eliminazione).
- **Parassita Radio Completo** (`scripts/entities/parassita_radio.gd`): salva clip vocali reali dal ring-buffer (`VoiceChatManager`), le deforma con pitch/flutter e crepitio statico (`build_warped_parasite_wav`) e le trasmette sia dal buio sia sui walkie-talkie vicini (con sincronizzazione Host -> Client e fallback procedurale).

### Fase 7 — Direzione Artistica Finale, Sound Design & Rendering `[x] Completata`
- Texture procedurali seamless `256x256` (`ProceduralSurfaceDetail` in `scripts/world/procedural_surface_detail.gd`) collegate via proiezione triplanare world-space allo shader `cw_toon_surface.gdshader` e `cw_stylized_puddle.gdshader` (pozzanghere increspate stilizzate con arco elettrico visivo), oltre all'attenuazione a distanza dell'outline in `cw_depth_normal_outline.gdshader`.
- Nebbia volumetrica calibrata (`volumetric_fog_emission_energy = 0.0`, `volumetric_fog_albedo = Color(0.56, 0.63, 0.74, 1)`) + `FogVolume` dedicati in settori e corridoi bui (`FloodedChamber`, `CryoPodChamber`, `HazmatGasStorage`, `ReactorCoolantPlant`, `TurbineHall`, `ContainmentCell`) mantenendo `#000000` assoluto dove non c'è luce.
- Sound design industriale completo (`DiegeticAudioSynth` + `IndustrialSoundscapeManager`): ronzio continuo `50Hz` su `PowerGenerator` e `PowerConsumer`, ventilazione condotti dell'impianto, clunk pesante meccanico su leve/spine/fusibili, passi su griglia metallica e pozzanghere d'acqua, sfrigolio elettrico e **taglio secco istantaneo** di ogni ronzio e ventilazione allo scatto del blackout.

### Fase 7.5 — Interfaccia Grafica Completa, Menù 3D, HUD Cel-Shaded & Impostazioni `[x] Completata`
- Libreria UI vettoriale custom (`scripts/ui/cw_ui_theme.gd`, `scripts/ui/cw_widgets.gd`, font open-source `Montserrat-Black`, `Montserrat-Bold`, `LiberationMono-Bold` in `assets/fonts/`): piastre smussate asimmetriche con bordi ink neri spessi, ombre nette hard-edge, bande hazard giallo/nero, icone vettoriali disegnate via `_draw()`, slider segmentati a 14 tacche, switch meccanici e selettore tute hazmat.
- `UIManager` (`scripts/ui/ui_manager.gd`) su `scenes/main.tscn`: Menù Principale **SOTTO TENSIONE** con telecamera 3D animata sullo `SpawnBay` + shader `cw_ui_backdrop.gdshader`, Menù di Pausa (`ESC`), scheda Co-op Host/Join con IP/porta e stato slot in tempo reale, e pannello Impostazioni persistenti (`user://settings.cfg`) su 3 schede (`AUDIO & VOCE`, `GRAFICA`, `COMANDI & HUD`).
- `GameHUD` (`scripts/ui/game_hud.gd`): HUD completa stile *Content Warning* / *PEAK* con header Turno/Quota/Watt/Countdown estrazione, tessere squadra Co-op live, stato biometrico + barra Stamina (collegata allo sprint in `PlayerController`) + oscilloscopio voce a 6 barre, card telemetria strumento impugnato, mirino espandibile con anello radiale `Hold E` + prompt contestuali in italiano e banner eventi cinematografici.

### Fase 8 — Steam Lobby, Co-op UX Overhaul, Bilanciamento & Build PC `[x] Completata`
- `SteamLobbyManager` (`scripts/network/steam_lobby_manager.gd`) + `steam_appid.txt`: integrazione dinamica GodotSteam (init Steamworks, creazione/ricerca/ingresso Lobby, overlay invito Steam, `+connect_lobby`, trasporto `SteamMultiplayerPeer` se installato) con fallback trasparente su ENet + **Codice Stanza corto** (`ST-XXXX-XXXX`) copiabile e decodificabile (anche da testo chat o IP diretto).
- **Co-op Online Zero-Config (`v1.2`):** `MqttWsClient` + `OnlineRoomPeer` (`MultiplayerPeerExtension`) con codici corti `ST-XXXXXX` su WebSocket TLS (`H`/`E`/`M`) per connessioni istantanee senza aprire porte né VPN (Iliad MAP-E, Fastweb CGNAT, 4G/5G) e upgrade automatico STUN + UDP hole-punching P2P, oltre a ricerca Wi-Fi (`UDP 47777`) filtrando schede virtuali (`192.168.56.*`).
- Bilanciamento completo centralizzato in `GameBalance` (`scripts/world/game_balance.gd`): rete elettrica (`2500W` generatore, `2.8s` tolleranza picco, `620–720W` substation, `1100W` turbina), cavi (`16.5–17.0m`), torcia a dinamo (`54s`, carica iniziale `80%`), scaling progressivo di numero/velocità entità e timer estrazione (`95s -> 78s`), più **Autodefibrillatore d'Emergenza in Solo** (`1` rianimazione automatica per turno dopo `4.5s` quando si gioca da soli).
- Preset export PC (`export_presets.cfg` per **Linux x86_64** e **Windows Desktop x86_64**), script `./build_pc.sh` e build ufficiali esportate (`build/windows/SottoTensione.exe` + `build/SottoTensione_Windows_x64.zip` e `build/linux/SottoTensione.x86_64`).
