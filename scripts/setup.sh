#!/usr/bin/env bash
# KhanaShare setup check. Fails clearly when a required tool is missing (brief §21).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/scripts/env.sh"

missing=0
need() {
  if command -v "$1" >/dev/null 2>&1; then
    printf "  ✓ %-12s %s\n" "$1" "$($2 2>&1 | head -1)"
  else
    printf "  ✗ %-12s MISSING — %s\n" "$1" "$3"; missing=1
  fi
}
echo "Checking toolchain…"
need flutter    "flutter --version"   "brew install --cask flutter"
need java       "java -version"       "brew install openjdk@17"
need node       "node -v"             "brew install node@24"
need firebase   "firebase --version"  "brew install firebase-cli"
need flutterfire "flutterfire --version" "dart pub global activate flutterfire_cli"
[ -d "$ANDROID_HOME/platforms" ] && echo "  ✓ Android SDK  $ANDROID_HOME" || { echo "  ✗ Android SDK missing — brew install --cask android-commandlinetools; sdkmanager platform-tools 'platforms;android-36' 'build-tools;36.0.0'"; missing=1; }
node -v | grep -q '^v24\.' || { echo "  ✗ Node 24 LTS required for Functions (found $(node -v))"; missing=1; }
[ "$missing" -eq 0 ] || { echo "Setup incomplete."; exit 1; }

echo "Installing dependencies…"
(cd "$ROOT/functions" && npm ci)
(cd "$ROOT/apps/mobile" && flutter pub get)
(cd "$ROOT/functions" && npm run build)
echo "Done. Next: firebase emulators:start --project demo-khanashare"
