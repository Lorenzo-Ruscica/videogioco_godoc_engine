# Roadmap di Sviluppo — Industrial Co-op Horror (Godot 4.7.2 3D)

## Scelte di Design Confermate
- **Visuale:** Prima persona (`Camera3D`), con corpo/tuta isolante, casco color-coded e visiera LED su layer visivo separato per i compagni e le telecamere esterne.
- **Cattura / Abbattimento:** Il giocatore entra in stato `DOWNED` con finestra di rianimazione (20s, tenendo premuto `E` per 3s); allo scadere diventa `ELIMINATED` per il round corrente e rivive all'inizio del round successivo.
- **Interfaccia 100% Diegetica (No HUD):** Nessuna barra o testo 2D su schermo; feedback solo tramite LED fisici, manometri analogici, visiere ed evidenziazione emissiva sugli oggetti guardati.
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

### Fase 5 — Loop Completo di Partita & Impianto Industriale
- Mappa modulare completa: Spawn (furgone/ascensore) → Sala Generatore → Settori/Cabine con zone allagate → Sala Turbina Centrale.
- `GameLoopManager`: attivazione turbina, conto alla rovescia, stato di frenesia delle entità, estrazione e respawn dei giocatori eliminati al round successivo.

### Fase 6 — Multiplayer Co-op (2–4), Voce Spaziale 3D & Parassita Radio Completo
- `NetworkManager` (ENet host-authoritative) con sincronizzazione giocatori, rete elettrica, cavi e entità.
- Tute isolanti, caschi colorati (Giallo, Arancione, Azzurro, Rosso) e visiera LED reattiva.
- Chat vocale di prossimità 3D con attenuazione e occlusione muri/porte + walkie-talkie a lunga distanza (troncamento su cattura).
- **Parassita Radio** completo con registrazione e riproduzione di brevi clip vocali dei giocatori.

### Fase 7 — Direzione Artistica Finale, Sound Design & Rendering
- Modelli low-poly rifiniti, materiali procedurali/low-res (`256x256` / `512x512`).
- Nebbia volumetrica nelle zone buie e rifinitura shader post-processing.
- Sound design completo: ronzio 50Hz, feedback pesante interruttori, taglio secco audio ambientale al blackout.

### Fase 8 — Steam Lobby, Bilanciamento & Build PC
- Integrazione GodotSteam (Lobby & P2P).
- Bilanciamento consumi Watt, cavi, torcia, entità ed export PC.
