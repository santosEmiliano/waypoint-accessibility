#!/usr/bin/env bash
# Compila Waypoint apuntando a una API.
#
#   ./compilar.sh web   https://api.waypoint.lifestyle
#   ./compilar.sh macos https://api.waypoint.lifestyle
#
# La dirección de la API se fija al compilar (--dart-define=API_URL), así que
# hay que compilar otra vez si cambia la dirección. Para el iPhone no hay build que subir:,
# se instala con `flutter run --release -d <id> --dart-define=API_URL=...`

set -euo pipefail

if [ "$#" -ne 2 ]; then
  echo "Uso: ./compilar.sh <web|macos> <URL de la API>"
  echo "Ejemplo: ./compilar.sh web https://api.waypoint.lifestyle"
  exit 1
fi

plataforma="$1"
api="${2%/}"

case "$api" in
  https://*) ;;
  http://localhost*|http://127.0.0.1*|http://192.168.*|http://10.*)
    echo "Aviso: $api no es HTTPS. Sirve para probar en tu red." ;;
  http://*)
    if [ "$plataforma" = "macos" ]; then
      echo "Error: macOS bloquea http hacia internet (y iOS también). Usar https://."
      exit 1
    fi
    echo "Aviso: con http el navegador no deja usar la cámara ni la ubicación.";;
  *)
    echo "Error: la URL debe empezar con https:// o http://."
    exit 1 ;;
esac

cd "$(dirname "$0")"
flutter pub get

case "$plataforma" in
  web)
    flutter build web --release --dart-define=API_URL="$api"
    echo
    echo "Listo build/web." ;;
  macos)
    flutter build macos --release --dart-define=API_URL="$api"
    echo
    echo "Listo: build/macos/Build/Products/Release/waypoint.app";;
  *)
    echo "Plataforma desconocida: $plataforma (usa web o macos)."
    exit 1
    ;;
esac
