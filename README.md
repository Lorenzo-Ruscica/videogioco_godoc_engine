# SOTTO TENSIONE — Industrial Co-op Horror (Godot 4.7.2 3D)

Gioco **horror industriale co-op online (1–4 giocatori)** in prima persona 3D sviluppato in **Godot `4.7.2-stable`** con stile cel-shaded / cartoon morbido (*Content Warning* / *PEAK*), buio assoluto (`0.0`), mappa procedurale diversa a ogni turno, rete elettrica fisica con cavi Verlet, chat vocale spaziale 3D + walkie-talkie e interfaccia grafica completa.

---

## Stato del Progetto — Tutte le Fasi Completate (`v1.0`)
- **Fase 1 `[x]`:** Setup 3D, prima persona (`PlayerController` con stamina), interazioni fisiche, stati giocatore (`NORMAL`, `RAGDOLL_STUN`, `DOWNED`, `ELIMINATED`).
- **Fase 2 `[x]`:** Rete elettrica (`PowerGridManager`), cavi fisici 3D Verlet, manometro `WattGauge3D`, salvavita, ciabatte, fusibili e pozzanghere conduttive.
- **Stile grafico & Mappa Procedurale `[x]`:** Rendering cel/toon + outline 3D stile *Content Warning* / *PEAK* (`cw_toon_surface.gdshader`, `cw_depth_normal_outline.gdshader`) e impianto procedurale da ~2.500–2.700 m² con **14 archetipi di stanze** e 63 modelli `.glb` CC0 Quaternius.
- **Fase 3 `[x]`:** Torcia a dinamo con manovella rumorosa, pacchi batteria, walkie-talkie con interferenze statiche, `LightSystem` & `NoiseBus`.
- **Fase 4 `[x]`:** `FacilityNavigator` (NavMesh + A* al buio) e 4 entità `.glb` animate: **Ombra Statica**, **Mangiacavi**, **Sovraccarico (`380V`)**, **Parassita Radio**.
- **Fase 5 `[x]`:** `GameLoopManager`, stabilizzazione Turbina Principale, conto alla rovescia estrazione con **frenesia entità**, fari rossi d'emergenza, pannelli LED 3D e pedana di estrazione (`ExtractionZone`).
- **Fase 6 `[x]`:** Multiplayer Co-op **ENet Host-Authoritative (`2–4` giocatori)** (`NetworkManager`), seed condiviso, tute color-coded, voce spaziale 3D con occlusione muri/porte, relay Walkie-Talkie con troncamento istantaneo su cattura/stun e **Parassita Radio completo** con mimicry vocale reale.
- **Fase 7 `[x]`:** Texture procedurali `256x256` (`ProceduralSurfaceDetail`), pozzanghere stilizzate, nebbia volumetrica calibrata + `FogVolume` nei settori bui, sound design completo (`50Hz`, clunk leve/spine/fusibili, passi metallo/acqua, taglio secco al blackout con `IndustrialSoundscapeManager`).
- **Fase 7.5 `[x]`:** Interfaccia grafica completa cel-shaded (`UIManager`, `GameHUD`, `CwUITheme`, `CwWidgets`): Menù Principale 3D, Pausa (`ESC`), pannello Co-op, Impostazioni persistenti (`Audio/Voce`, `Grafica`, `Comandi/HUD`) e HUD di gioco reattiva.
- **Fase 8 `[x]`:** `SteamLobbyManager` (pronto per `GodotSteam` + fallback ENet con Codici Stanza `ST-...`), bilanciamento centralizzato (`GameBalance`, Autodefibrillatore Solo `1x/turno`, scaling per round/giocatori) e preset/script build PC (`export_presets.cfg`, `build_pc.sh`).

---

## Come Giocare (Solo & Co-op)

### Controlli Principali
- `WASD` movimento · `Shift` corsa (consuma stamina) · `Spazio` salto
- `E` interagisci / raccogli / collega spina / leva / fusibile (`Tieni E` per rianimare compagni o attivare la consolle turno)
- `Click Sinistro` accendi torcia / trasmetti walkie-talkie (`V` PTT alternativo)
- `F` tieni premuto per ricarica dinamo torcia / premi per accendere-spegnere walkie-talkie
- `G` posa oggetto · `Click Destro` lancia oggetto · `ESC` Menù di Pausa
- Scorciatoie rete rapide: `F7` Host · `F8` Join (oltre al pannello **Co-op** nel Menù e alla consolle 3D nello `SpawnBay`)

### Giocare in Co-op (Linux / Windows)
1. **Host:** dal Menù Principale clicca **`OSPITA CO-OP (HOST)`** → **`CREA LOBBY / AVVIA HOST`** (porta `7777` UDP) e clicca **`INVITA AMICI / COPIA CODICE STANZA`**.
2. **Client (anche su Windows):** clicca **`UNISCITI A SQUADRA`**, incolla l'IP dell'Host (o il Codice Stanza `ST-...`) e clicca **`UNISCITI TRAMITE IP O CODICE`**.
   - **Stessa LAN/Wi-Fi:** usa l'IP locale dell'Host (es. `192.168.1.X`).
   - **Via Internet:** usa **Tailscale / ZeroTier / Radmin VPN** (zero configurazione router) oppure apri la porta **`7777 UDP`** sul router dell'Host.

---

## Export & Build PC (Linux e Windows `.exe`)
Con i template di esportazione Godot `4.7.2.stable` installati (`Editor -> Gestisci modelli di esportazione`), esegui dalla root del progetto:
```bash
./build_pc.sh
```
Lo script genera nella cartella `build/` (esclusa da Git):
- `build/windows/SottoTensione.exe` + **`build/SottoTensione_Windows_x64.zip`** (archivio pronto da inviare su Windows senza dover installare Godot)
- `build/linux/SottoTensione.x86_64`

---

## Continuità Multi-PC (Antigravity + Godot)

### 1. Sul secondo PC (la prima volta)
1. Clona la repository (o aggiorna con `git pull`):
   ```bash
   git clone https://github.com/Lorenzo-Ruscica/videogioco_godoc_engine.git
   ```
2. Apri il progetto in **Godot `4.7.2-stable`** e aprilo come workspace in **Antigravity**.
3. Collega l'MCP di Godot dal pannello **Godot AI** in basso a destra nell'editor (`Configure an AI client ->`, con `uv`/`uvx` installato).
4. Nella nuova chat di Antigravity incolla:
   > `Leggi AGENTS.md, docs/HANDOVER_CONTESTO.md e docs/ROADMAP.md per recuperare tutto il contesto del progetto.`

### 2. Lavoro quotidiano tra due PC
- **Prima di iniziare:** esegui `git pull`.
- **Quando finisci:** chiedi ad Antigravity *"aggiorna i docs e pusha su GitHub"* (oppure `git add -A && git commit -m "Aggiornamento" && git push origin main`).
