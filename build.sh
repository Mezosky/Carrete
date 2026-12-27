#!/bin/bash
# Compila Carrete y arma build/Carrete.app. Requiere Xcode o las Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Carrete"
APP="build/Carrete.app"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Publica el binario por reemplazo atómico para respetar una reproducción en curso con --no-open.
cp -f "$BIN" "$APP/Contents/MacOS/Carrete.new"
mv -f "$APP/Contents/MacOS/Carrete.new" "$APP/Contents/MacOS/Carrete"
PREVIOUS_ICON="$(plutil -extract CFBundleIconFile raw "$APP/Contents/Info.plist" 2>/dev/null || true)"
cp -f Support/Info.plist "$APP/Contents/Info.plist"
# Una ruta distinta por diseño evita reutilizar la imagen anterior de IconServices.
ICON="Carrete-$(shasum -a 256 Support/Carrete.icns | cut -c1-12)"
cp -f Support/Carrete.icns "$APP/Contents/Resources/$ICON.icns"
plutil -replace CFBundleIconFile -string "$ICON" "$APP/Contents/Info.plist"
if [[ "$PREVIOUS_ICON" =~ ^Carrete(-[0-9a-f]{12})?$ && "$PREVIOUS_ICON" != "$ICON" && -f "$APP/Contents/Resources/$PREVIOUS_ICON.icns" ]]; then
  mv "$APP/Contents/Resources/$PREVIOUS_ICON.icns" .build/
fi
codesign --force --sign - "$APP" >/dev/null

touch "$APP"
if [ "$PREVIOUS_ICON" != "$ICON" ]; then
  REGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
  if [ -x "$REGISTER" ]; then "$REGISTER" -f "$PWD/$APP" || true; fi
fi
echo "Listo: $PWD/$APP"
if [ "${1:-}" != "--no-open" ]; then
  # Cierra la versión anterior para que se abra la recién compilada.
  pkill -x Carrete 2>/dev/null && sleep 1 || true
  open "$APP"
fi
