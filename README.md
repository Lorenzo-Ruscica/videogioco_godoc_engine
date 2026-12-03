# Videogioco Godot — Industrial Co-op Horror (3D)

Progetto **Godot `4.7.2-stable`** realizzato con Antigravity + `godot-ai` MCP.

## Come spostarti facilmente tra due PC

### 1. Sul nuovo PC (la prima volta)
1. Clona la repository:
   ```bash
   git clone https://github.com/Lorenzo-Ruscica/videogioco_godoc_engine.git
   ```
2. Apri la cartella del progetto in **Godot `4.7.2-stable`** e aprila come workspace in **Antigravity**.
3. Collega l'MCP di Godot dal pannello **Godot AI** in basso a destra nell'editor (`Configure an AI client ->`, con `uv`/`uvx` installato).
4. Nella nuova chat di Antigravity incolla questo messaggio:
   > `Leggi AGENTS.md, docs/HANDOVER_CONTESTO.md e docs/ROADMAP.md per recuperare tutto il contesto del progetto. Quando sei pronto passiamo alla Fase 5.`

### 2. Ogni volta che cambi PC (lavoro quotidiano)
- **Prima di iniziare su un PC:** esegui `git pull` (o chiedi ad Antigravity *"scarica gli ultimi aggiornamenti da GitHub"*).
- **Quando hai finito su quel PC:** chiedi ad Antigravity *"aggiorna HANDOVER_CONTESTO e pusha tutto su GitHub"* (oppure `git add -A && git commit -m "Aggiornamento" && git push`).

## Stato attuale
- **Fase 1:** Setup 3D, prima persona, interazioni diegetiche, stati giocatore `[x]`
- **Fase 2:** Rete elettrica, cavi fisici Verlet, manometro 3D, salvavita, pozzanghere `[x]`
- **Stile grafico & Mappa:** Rendering cel/toon + outline 3D stile *Content Warning* / *PEAK* & complesso industriale procedurale diverso a ogni round `[x]`
- **Fase 3:** Torcia a dinamo, walkie-talkie con interferenze, `LightSystem` & `NoiseBus` `[x]`
- **Fase 4:** `FacilityNavigator`, Ombra Statica, Mangiacavi, Sovraccarico (`380V`), Parassita Radio `[x]`
- **Fase 5:** Loop completo di partita & Estrazione *(prossimo passo)*
