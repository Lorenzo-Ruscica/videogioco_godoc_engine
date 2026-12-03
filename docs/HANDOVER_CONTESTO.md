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
- **Interfaccia 100% Diegetica (ZERO HUD 2D):** nessuna barra o testo 2D a schermo; tutto è fisico 3D (manometro con lancetta vibrante, LED su torcia/walkie/prese/cabine, visiera reattiva, evidenziazione sugli oggetti guardati).
- **Architettura Multiplayer-First:** logica pronta per host-authoritative (ENet in Fase 6, Steam Lobby/P2P in Fase 8).

---

## 2. Decisioni Stilistiche & Feedback Utente Consolidati
- **Asset 3D:** modelli low-poly CC0 Quaternius già inclusi in `assets/models/` (`ATTRIBUTION.md`). **Non sostituire gli asset esistenti.**
- **Stile Visivo Approvato:** rendering **cel/toon morbido + outline 3D stile *Content Warning* / *PEAK***:
  - `assets/shaders/cw_toon_surface.gdshader` applicato a runtime da `scripts/main.gd` su tutti i materiali non emissivi.
  - `assets/shaders/cw_depth_normal_outline.gdshader` su `Player/Head/Camera3D/OutlinePostQuad` (legge `hint_depth_texture` linearizzata Reversed-Z + `hint_normal_roughness_texture`, zero cerchi di banding sul pavimento, zero linee nelle aree a buio assoluto).
  - **Scartato dall'utente:** niente bordi neri tipo maschera casco agli angoli dello schermo e niente distorsione fisheye (`helmet_visor.gdshader` si limita a `discard` durante il gameplay normale e applica solo `shock_glitch` / `downed_pulse`).
- **Buio Assoluto (`0.0`):** nelle aree non illuminate la luce ambiente è `0.0` (nero pieno `#000000`).
- **Mappa Procedurale:** l'impianto è generato proceduralmente ogni round su griglia `4m × 4m` (~`100–115` macro-celle, ~`1600–1800 m²`, `10` stanze, `2` anelli di corridoi).

---

## 3. Stato Attuale — Fasi 1–4 Completate (0 Errori / 0 Warning)

### Controlli Attuali (InputMap salvato in `project.godot`)
- `WASD` movimento, `Shift` corsa (rumorosa), `Spazio` salto
- `E` (`interact`): raccogli / collega spina / leva / inserisci fusibile (o ricarica silenziosa torcia da pacco batteria); **tieni premuto `E` `3s`** per rianimare, **tieni premuto `E` `1.5s`** sulla consolle arancione sul retro dello `SpawnBay` per generare subito un nuovo round procedurale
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
- **Impianto Procedurale & Entità nel Buio (Fase 4):**
  - `scripts/world/procedural_facility_generator.gd`: genera `SpawnBay`, `CentralHub`, `3 Substation`, `StorageBay`, `FloodedChamber`, `TurbineHall`, corridoi ad anello e pericoli.
  - `scripts/world/facility_navigator.gd` (`NavigationRegion3D`): `NavigationMesh` saldata + A* attraverso porte evitando la luce.
  - `scripts/entities/dark_entity_base.gd` & `entity_director.gd`: Layer `6` (`Entities`), spawn solo a luminosità zero (`>= 16m` dallo spawn), supporto `set_frenzy_mode(bool)` già pronto per la Fase 5, rilevamento collegamenti HV errati (`SovraccaricoAnomaly`).
  - `scripts/entities/ombra_statica.gd` (`scenes/entities/ombra_statica.tscn`)
  - `scripts/entities/mangiacavi.gd` (`scenes/entities/mangiacavi.tscn`)
  - `scripts/entities/sovraccarico_anomaly.gd` (`scenes/entities/sovraccarico_anomaly.tscn`)
  - `scripts/entities/parassita_radio.gd` (`scenes/entities/parassita_radio.tscn`)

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

## 5. Prossimo Passo Pronto — Fase 5 (`Loop Completo di Partita & Estrazione`)
Quando l'utente dice di procedere alla **Fase 5** dal nuovo PC, implementare:
1. **`GameLoopManager`** (`scripts/world/game_loop_manager.gd`, host-authoritative):
   - Collega il segnale/stato di attivazione di **`MainTurbine`** nella `TurbineHall` (alimentata + fusibile + leva ON).
   - Alla riattivazione della turbina avvia la fase di **Estrazione**:
     - Conto alla rovescia configurabile (es. `75s–90s`) mostrato solo **diegeticamente in 3D** (fari di emergenza rossi lampeggianti / allarme acustico / display o colonne LED sullo `SpawnBay` e sulle cabine — **zero HUD 2D!**).
     - Chiama `entity_director.set_frenzy_mode(true)` per mandare le entità in stato di frenesia e accorciare i cooldown.
   - **Zona di Estrazione nello `SpawnBay`** (area/consolle ascensore di servizio): quando tutti i giocatori vivi sono nell'area di estrazione (o azionano la leva di estrazione durante il countdown) → round vinto → chiamata a `main.start_next_round()` con nuova mappa procedurale e respawn di eventuali giocatori `ELIMINATED`.
   - **Condizione di sconfitta / wipe:** se tutti i giocatori diventano `ELIMINATED` prima dell'estrazione → reset automatico di un nuovo round dallo `SpawnBay` (`main.start_next_round()`).
2. Aggiornare `docs/ROADMAP.md` (`Fase 5 [x] Completata`) e questo file (`docs/HANDOVER_CONTESTO.md`) prima del push su GitHub.
