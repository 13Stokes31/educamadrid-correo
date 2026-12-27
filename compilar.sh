#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
flutter pub get
# Sin las rutas de este equipo dentro del programa.
export RUSTFLAGS="--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo --remap-path-prefix=$PWD=/buzon"
case "${1:-linux}" in
  linux)
    cargo build --locked --release --manifest-path rust/Cargo.toml
    flutter build linux --release --no-pub
    echo "Ejecuta build/linux/x64/release/bundle/buzon en Linux x86-64"
    ;;
  android)
    # Requiere el SDK y NDK de Android ya configurados, y cargo-ndk.
    rustup target add aarch64-linux-android
    (cd rust && cargo ndk -t arm64-v8a --platform 24 -o ../android/app/src/main/jniLibs build --locked --release)
    flutter build apk --release --target-platform android-arm64 --no-pub
    [ -e android/key.properties ] || echo "Sin android/key.properties: firmado con la clave de pruebas, no lo repartas" >&2
    echo "APK en build/app/outputs/flutter-apk/app-release.apk"
    ;;
  *) echo "Uso: ./compilar.sh linux | android" >&2; exit 2 ;;
esac
