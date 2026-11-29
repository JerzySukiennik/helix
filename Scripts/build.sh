#!/bin/bash
# Helix build helper. Usage: Scripts/build.sh mac|run|install|device|media|launch|diag (mac = build the Mac app, run = build and open it, install = release build into /Applications, device = build, sign and install on the paired iPhone, media = copy songs and sounds to the iPhone, launch = start it on the iPhone, diag = pull the probe report from the iPhone)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MODE="${1:-mac}"
DERIVED="$ROOT/.build"
BUNDLE="fun.gzowo.helix"
TEAM="$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | awk -F'= ' '/organizationalUnitName/{print $2}')"
cd "$ROOT"

phone() {
  local list
  list="$(mktemp)"
  xcrun devicectl list devices --json-output "$list" >/dev/null 2>&1 || true
  python3 -I -c "import json,sys; d=json.load(open(sys.argv[1]))['result']['devices']; print(next((x['hardwareProperties']['udid'] for x in d if x.get('hardwareProperties',{}).get('deviceType')=='iPhone' and x.get('connectionProperties',{}).get('pairingState')=='paired'), ''))" "$list" 2>/dev/null || true
  rm -f "$list"
}

if [ "$MODE" = "mac" ] || [ "$MODE" = "run" ]; then
  xcodegen generate --quiet
  nice -n 10 xcodebuild -project Helix.xcodeproj -scheme HelixMac -configuration Debug -derivedDataPath "$DERIVED" \
    DEVELOPMENT_TEAM="$TEAM" -jobs 2 -quiet build
  APP="$DERIVED/Build/Products/Debug/Helix.app"
  echo "$APP"
  if [ "$MODE" = "run" ]; then open "$APP"; fi
elif [ "$MODE" = "install" ]; then
  xcodegen generate --quiet
  nice -n 10 xcodebuild -project Helix.xcodeproj -scheme HelixMac -configuration Release -derivedDataPath "$DERIVED" \
    DEVELOPMENT_TEAM="$TEAM" -jobs 2 -quiet build
  pkill -x Helix 2>/dev/null || true
  sleep 1
  rm -rf /Applications/Helix.app
  cp -R "$DERIVED/Build/Products/Release/Helix.app" /Applications/Helix.app
  echo "/Applications/Helix.app"
elif [ "$MODE" = "device" ]; then
  xcodegen generate --quiet
  UDID="$(phone)"
  if [ -z "$UDID" ]; then echo "No paired iPhone found" >&2; exit 1; fi
  nice -n 10 xcodebuild -project Helix.xcodeproj -scheme Helix -configuration Release -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" -jobs 2 -quiet build
  for attempt in 1 2 3 4 5; do
    xcrun devicectl device info details --device "$UDID" >/dev/null 2>&1 || true
    if xcrun devicectl device install app --device "$UDID" "$DERIVED/Build/Products/Release-iphoneos/Helix.app" >/dev/null 2>&1; then
      echo "installed on the iPhone (attempt $attempt)"
      KEEP="$HOME/.helix-ios"
      mkdir -p "$KEEP"
      cp "$DERIVED/Build/Products/Release-iphoneos/Helix.app/embedded.mobileprovision" "$KEEP/profile.mobileprovision" 2>/dev/null || true
      if [ "$ROOT" != "$KEEP/src" ]; then
        rsync -a --delete --exclude .build --exclude Media --exclude Niepotrzebne --exclude .git --exclude Helix.xcodeproj "$ROOT/" "$KEEP/src/"
      fi
      exit 0
    fi
    sleep 3
  done
  echo "Install failed: the iPhone did not answer over Wi-Fi" >&2
  exit 1
elif [ "$MODE" = "media" ]; then
  UDID="$(phone)"
  for part in Show Cello Sounds Songs; do
    [ -d "$ROOT/Media/$part" ] || continue
    for attempt in 1 2 3; do
      if xcrun devicectl device copy to --device "$UDID" --domain-type appDataContainer --domain-identifier "$BUNDLE" \
        --source "$ROOT/Media/$part" --destination "Documents/Media/$part" >/dev/null 2>&1; then
        echo "copied $part"
        break
      fi
      sleep 4
    done
  done
elif [ "$MODE" = "launch" ]; then
  xcrun devicectl device process launch --device "$(phone)" "$BUNDLE"
elif [ "$MODE" = "diag" ]; then
  OUT="$ROOT/Niepotrzebne/diag"
  mkdir -p "$OUT"
  xcrun devicectl device copy from --device "$(phone)" --domain-type appDataContainer --domain-identifier "$BUNDLE" \
    --source Documents/diag-ios.txt --destination "$OUT/diag-ios.txt"
  cp "$HOME/Library/Application Support/Helix/diag-mac.txt" "$OUT/diag-mac.txt" 2>/dev/null || true
  ls -la "$OUT"
else
  echo "Unknown mode: $MODE" >&2
  exit 1
fi
