#!/usr/bin/env bash
# Genera el icono de Buzón para Android, Linux y Windows a partir de los dos SVG de esta
# carpeta. `buzon-pequeno.svg` es el mismo con menos margen: por debajo de 40 píxeles, el
# sobre del otro no se distingue. Necesita rsvg-convert (librsvg) y magick (ImageMagick). Los
# iconos junto al reloj los dibuja bandeja.py.
set -euo pipefail
cd "$(dirname "$0")"
raiz=../..; id=org.proyectocorreo.buzon
pinta() { rsvg-convert -w "$1" "$([ "$1" -lt 40 ] && echo buzon-pequeno.svg || echo buzon.svg)" -o "$2"; }

# Android 7: imagen fija. Desde Android 8 se usa mipmap-anydpi-v26, y la forma la pone el móvil.
for par in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
  pinta "${par#*:}" "$raiz/android/app/src/main/res/mipmap-${par%:*}/ic_launcher.png"
done

for lado in 16 22 24 32 48 64 128 256; do
  carpeta="$raiz/linux/share/icons/hicolor/${lado}x$lado/apps"
  mkdir -p "$carpeta"; pinta "$lado" "$carpeta/$id.png"
done
mkdir -p "$raiz/linux/share/icons/hicolor/scalable/apps"
cp buzon.svg "$raiz/linux/share/icons/hicolor/scalable/apps/$id.svg"

tmp=$(mktemp -d)
for lado in 16 20 24 32 40 48 64 128 256; do pinta "$lado" "$tmp/$(printf %03d "$lado").png"; done
magick "$tmp"/*.png "$raiz/windows/runner/resources/app_icon.ico"

python3 bandeja.py
