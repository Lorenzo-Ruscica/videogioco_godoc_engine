# Project Guidelines — Videogioco Godot (3D Co-op Industrial Horror)

## Onboarding & Continuità Multi-PC (IMPORTANTE)
- **Alla prima apertura su un nuovo PC o nuova chat Antigravity**, leggi subito [docs/HANDOVER_CONTESTO.md](docs/HANDOVER_CONTESTO.md) e [docs/ROADMAP.md](docs/ROADMAP.md) per ereditare tutta la storia, le decisioni di design, lo stato delle fasi e le preferenze dell'utente.
- Rispondi sempre in **italiano**, in modo conciso e pratico.
- Procedi **una fase alla volta** e fermati dopo la verifica in Godot aspettando l'ok esplicito dell'utente prima di iniziare la fase successiva.
- **Direzione visiva consolidata (NON cambiare senza richiesta esplicita):**
  - Stile **3D cel-shaded / cartoon morbido stile *Content Warning* / *PEAK*** tramite [assets/shaders/cw_toon_surface.gdshader](assets/shaders/cw_toon_surface.gdshader) e [assets/shaders/cw_depth_normal_outline.gdshader](assets/shaders/cw_depth_normal_outline.gdshader) (quad su `Camera3D/OutlinePostQuad`).
  - **NON** rimuovere o sostituire gli asset `.glb` Quaternius in `assets/models/`.
  - **NON** aggiungere bordi neri agli angoli dello schermo né distorsioni fisheye (`helmet_visor.gdshader` resta trasparente durante il gioco normale e si attiva solo per `shock_glitch` e `downed_pulse`).
  - **Buio assoluto (`0.0`):** le aree non illuminate restano completamente nere (`#000000`).
- **Impianto procedurale:** la mappa viene generata proceduralmente (`ProceduralFacilityGenerator`) grande e diversa a ogni round; `Main` gestisce i round e ricompila `NavigationMesh` (`FacilityNavigator`), sensori (`LightSystem`, `NoiseBus`) ed entità (`EntityDirector`).
- **Regola `project.godot`:** NON sovrascrivere `project.godot` via `write_file`; usa sempre i tool `godot-ai` (`project_manage`, `input_map_manage`) per mantenere intatto l'autoload `_mcp_game_helper`.
- **Sincronizzazione multi-PC su richiesta:** quando l'utente chiede di salvare/aggiornare su GitHub, aggiorna prima `docs/HANDOVER_CONTESTO.md` e `docs/ROADMAP.md` con i nuovi progressi, poi esegui `git add`, `git commit` e `git push origin main`.

## Environment & Structure
- **Engine:** Godot `4.7.2-stable` (`godot` on `PATH`, symlinked at `~/.local/bin/godot` su Linux principale).
- **Project structure:**
  - `scenes/` — `.tscn` scene files organized by domain: `world/`, `player/`, `items/`, `electrical/`, `entities/` (entry point: `res://scenes/main.tscn`).
  - `scripts/` — `.gd` GDScript files organized by domain: `interaction/`, `items/`, `player/`, `world/`, `electrical/`, `entities/`, `network/`.
  - `assets/` — game assets organized under `materials/`, `shaders/`, `models/`, `audio/`, `sprites/`, and `fonts/`.
  - `docs/` — design roadmap (`ROADMAP.md`) & cross-PC chat handover (`HANDOVER_CONTESTO.md`).
  - `addons/godot_ai/` — Godot AI MCP editor plugin (`v4.4.2`).

## 3D Physics Layers
- Layer 1 (`1`): `Environment`
- Layer 2 (`2`): `Player`
- Layer 3 (`4`): `Interactable`
- Layer 4 (`8`): `Props`
- Layer 5 (`16`): `Hazards`
- Layer 6 (`32`): `Entities`

## GDScript & Architecture Conventions
- Use explicit static typing for variables, parameters, and return types (e.g., `var speed: float = 4.2`, `func _ready() -> void:`).
- Use `snake_case` for file names, variables, functions, and signals.
- Use `PascalCase` for node names and `class_name` declarations.
- Prefer Godot signals for decoupling between scenes, gameplay systems, and diegetic feedback rather than hard-coded parent/sibling paths.
- **UI & HUD Stilizzata + Diegetica:** oltre ai feedback diegetici 3D (LED, manometro, visiere), `UIManager` e `GameHUD` (`scripts/ui/`) forniscono Menù Principale 3D, Pausa (`ESC`), pannello Co-op, Impostazioni (`Audio/Voce`, `Grafica`, `Comandi/HUD`) e HUD cel-shaded vettoriale coordinata allo stile *Content Warning* / *PEAK* (attivabile/disattivabile nelle Impostazioni).
- **Multiplayer Readiness:** Keep core state transitions (power grid, interactions, player states, AI) host-authoritative and cleanly decoupled from local presentation.

## Godot AI MCP Workflow
- When the Godot editor is open and the **Godot AI** MCP server is connected, prefer Godot AI MCP tools for live scene/node, UI, material, and animation edits as well as runtime verification and error checks.
- When the editor is closed or for quick syntax/import checks, use headless CLI validation:
  `godot --headless --path . --quit`
