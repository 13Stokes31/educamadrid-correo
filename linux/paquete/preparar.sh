#!/usr/bin/env bash
# Crea el .tar.gz para repartir, con lo que deja ./compilar.sh linux.
set -euo pipefail
cd "$(dirname "$0")/../.."
bundle=build/linux/x64/release/bundle
version=$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml)
nombre="buzon-$version-linux-x86_64"

# Algunas distribuciones, como CachyOS, marcan lo que se compila en ellas como «solo para
# procesadores modernos», y en los demás el programa no llega a abrirse.
notas=$(readelf -nW "$bundle/buzon" "$bundle"/lib/*.so)
if grep -qE 'ISA needed:.*x86-64-v[234]' <<<"$notas"; then
  echo "Compilado aquí no se abriría en procesadores antiguos: usa .github/workflows/linux.yml" >&2
  exit 1
fi

temporal=$(mktemp -d)
cp -R "$bundle" "$temporal/$nombre"
cp LICENSE "$temporal/$nombre/"
cp assets/letra/OFL.txt "$temporal/$nombre/Licencia de la letra.txt"
chmod -R u=rwX,go=rX "$temporal/$nombre"
mkdir -p build/entrega
tar -C "$temporal" --owner=0 --group=0 -czf "build/entrega/$nombre.tar.gz" "$nombre"
echo "build/entrega/$nombre.tar.gz"
