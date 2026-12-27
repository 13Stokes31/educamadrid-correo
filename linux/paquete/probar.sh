#!/usr/bin/env bash
# Abre la demo del .tar.gz en una pantalla virtual y deja capturas en build/entrega/capturas.
# Ahí no hay almacén de contraseñas: Buzón tiene que avisar y seguir abierto.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [ "${1:-}" != dentro ]; then
  exec dbus-run-session -- env -u SECRET_BACKEND GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1 \
    xvfb-run -a -s '-screen 0 1280x810x24' "$0" dentro
fi
carpeta=$(mktemp -d)
capturas=build/entrega/capturas
mkdir -p "$capturas"
tar -xzf build/entrega/buzon-*-linux-x86_64.tar.gz -C "$carpeta"
export XDG_DATA_HOME="$carpeta/datos" XDG_CONFIG_HOME="$carpeta/ajustes"
programa=("$carpeta"/buzon-*/buzon)
"${programa[0]}" &
buzon=$!
trap 'kill $buzon' EXIT
pulsa() { xdotool mousemove "$1" "$2"; sleep .3; xdotool click 1; sleep 5; }
sleep 12
import -window root "$capturas/1-entrada.png"
pulsa 640 500
import -window root "$capturas/2-demo.png"
pulsa 400 605
import -window root "$capturas/3-mensaje.png"
kill -0 $buzon
