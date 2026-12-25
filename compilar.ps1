$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
flutter pub get
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
cargo build --locked --release --manifest-path rust/Cargo.toml
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
flutter build windows --release --no-pub
exit $LASTEXITCODE
