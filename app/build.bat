@echo off
rem Release-Build. Die App-ID kommt als Compile-time-Konstante aus prod.config.json
rem ({"ID": "..."}, gitignored) - es wird KEINE .env mehr in die APK gepackt.
rem Debug/Run genauso: flutter run --dart-define-from-file=prod.config.json
cd /d "%~dp0"

if not exist prod.config.json (
  echo prod.config.json fehlt - Format: {"ID": "..."}
  exit /b 1
)

flutter build apk ^
  --release ^
  --split-per-abi ^
  --obfuscate ^
  --split-debug-info=./debug_info ^
  --dart-define-from-file=prod.config.json ^
  %*
