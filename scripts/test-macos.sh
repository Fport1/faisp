#!/usr/bin/env bash
# Prueba de verdad en un Mac: instala desde el .dmg y pulsa «Actualizar» contra un servidor local con una
# versión 99.0.0. Comprueba que la app se cambia, se reabre y conserva los datos.
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d); APP="$T/Apps/faisp.app"; PLIST="$APP/Contents/Info.plist"
ver() { /usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$1"; }
fallo() { echo "[mac] FALLO $1"; cat "$T"/*.log 2>/dev/null || true; exit 1; }
trap 'pkill -f "$T/Apps/faisp.app" || true; kill $(jobs -p) 2>/dev/null || true' EXIT

mkdir -p "$T/Apps" "$T/web" "$T/mnt"
hdiutil attach dist/faisp-macos.dmg -nobrowse -readonly -mountpoint "$T/mnt" >/dev/null
[ -d "$T/mnt/faisp.app" ] && [ "$(readlink "$T/mnt/Aplicaciones")" = /Applications ] || fallo 'el .dmg no trae faisp.app y Aplicaciones'
ditto "$T/mnt/faisp.app" "$APP"; hdiutil detach "$T/mnt" >/dev/null
codesign --verify --deep --strict "$APP" || fallo 'firma del .dmg'
lipo -archs "$APP/Contents/MacOS/faisp" | grep -q x86_64 && lipo -archs "$APP/Contents/MacOS/faisp" | grep -q arm64 || fallo 'no es universal'
echo "[mac] ok    el .dmg instala faisp $(ver "$PLIST") ($(lipo -archs "$APP/Contents/MacOS/faisp"))"

# «Versión nueva»: la misma app con otro número, firmada de nuevo
ditto "$APP" "$T/new/faisp.app"
/usr/libexec/PlistBuddy -c 'Set CFBundleShortVersionString 99.0.0' "$T/new/faisp.app/Contents/Info.plist"
codesign --force --deep -s - "$T/new/faisp.app"
ditto -c -k --sequesterRsrc --keepParent "$T/new/faisp.app" "$T/web/faisp-macos.zip"
json() { echo "{\"version\":\"99.0.0\",\"files\":{\"macosUpdate\":{\"size\":1,\"sha256\":\"$1\"}}}" > "$T/web/version.json"; }
json 0000
(cd "$T/web" && exec python3 -m http.server 4500 --bind 127.0.0.1 >"$T/web.log" 2>&1) &
for _ in $(seq 60); do curl -sf http://127.0.0.1:4500/version.json >/dev/null && break; sleep 0.5; done
curl -sf http://127.0.0.1:4500/version.json >/dev/null || fallo 'el servidor de prueba no arranca'

FAISP_UPDATE_BASE=http://127.0.0.1:4500 "$APP/Contents/MacOS/faisp" --headless --port 4399 --data "$T/data" >"$T/app.log" 2>&1 &
PID=$!
for _ in $(seq 60); do curl -sf http://127.0.0.1:4399/api/state >/dev/null && break; sleep 0.5; done
R=$(curl -s http://127.0.0.1:4399/api/update/check); [[ "$R" == *'"available":true'* ]] || fallo "no avisa de la versión nueva: $R"

instala() { curl -s -X POST -H 'X-Faisp: 1' http://127.0.0.1:4399/api/update/install; }
R=$(instala); [[ "$R" == *'no coincide'* ]] || fallo "acepta una descarga con otra huella: $R"
echo '[mac] ok    rechaza una descarga cuya huella no coincide'
json "$(shasum -a 256 "$T/web/faisp-macos.zip" | cut -d' ' -f1)"
R=$(instala); [[ "$R" == *'"ok":true'* ]] || fallo "la actualización da error: $R"
for _ in $(seq 60); do [ "$(ver "$PLIST" 2>/dev/null)" = 99.0.0 ] && break; sleep 0.5; done
[ "$(ver "$PLIST")" = 99.0.0 ] || fallo 'la app no se cambió'
kill -0 $PID 2>/dev/null && fallo 'la versión anterior sigue abierta'
codesign --verify --deep "$APP" || fallo 'firma tras actualizar'
[ -f "$T/data/config.json" ] || fallo 'se perdieron los datos'
[ "$(ls "$T/Apps")" = faisp.app ] || fallo "quedaron restos: $(ls "$T/Apps")"
echo '[mac] ok    «Actualizar» cambia la app y conserva los datos'
for _ in $(seq 40); do pgrep -f "$APP/Contents/MacOS/faisp" >/dev/null && break; sleep 0.5; done
pgrep -f "$APP/Contents/MacOS/faisp" >/dev/null || fallo 'no se volvió a abrir'
echo '[mac] ok    se vuelve a abrir sola'
