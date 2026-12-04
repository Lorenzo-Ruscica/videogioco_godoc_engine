#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"

TEMPLATE_DIR="${HOME}/.local/share/godot/export_templates/4.7.2.stable"
mkdir -p build/linux build/windows

echo "=== [1/2] Build Linux PC ==="
if [ -f "${TEMPLATE_DIR}/linux_release.x86_64" ]; then
  godot --headless --path "$PROJECT_DIR" --export-release "Linux" "build/linux/SottoTensione.x86_64"
  cp -f steam_appid.txt build/linux/steam_appid.txt
  echo "OK: Eseguibile Linux ufficiale esportato in build/linux/SottoTensione.x86_64"
else
  godot --headless --path "$PROJECT_DIR" -s res://scripts/tools/pack_release_pck.gd
  GODOT_BIN="$(command -v godot)"
  cp -f "$GODOT_BIN" build/linux/SottoTensione.x86_64
  chmod +x build/linux/SottoTensione.x86_64
  cp -f steam_appid.txt build/linux/steam_appid.txt
  echo "OK: Pacchetto SottoTensione.pck + launcher Linux pronto in build/linux/SottoTensione.x86_64"
fi

echo "=== [2/2] Build Windows Desktop PC ==="
if [ -f "${TEMPLATE_DIR}/windows_release_x86_64.exe" ]; then
  godot --headless --path "$PROJECT_DIR" --export-release "Windows Desktop" "build/windows/SottoTensione.exe"
  cp -f steam_appid.txt build/windows/steam_appid.txt
  rm -f build/SottoTensione_Windows_x64.zip
  (cd build/windows && zip -q -r ../SottoTensione_Windows_x64.zip SottoTensione.exe steam_appid.txt)
  echo "OK: Eseguibile Windows esportato in build/windows/SottoTensione.exe"
  echo "OK: Archivio pronto da inviare in build/SottoTensione_Windows_x64.zip"
else
  echo "INFO: Modello export Windows (4.7.2.stable) non ancora scaricato in ${TEMPLATE_DIR}."
  echo "      Da Godot: Editor -> Gestisci modelli di esportazione -> Scarica e Installa, poi riesegui ./build_pc.sh"
fi
