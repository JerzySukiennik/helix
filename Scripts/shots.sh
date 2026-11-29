#!/bin/bash
# Renders Helix screens to Niepotrzebne/shots and joins the phone ones into a contact sheet. Usage: Scripts/shots.sh lab,stage,song [mac]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Niepotrzebne/shots"
rm -rf "$OUT"
HELIX_SHOTS="${1:-lab}" nice -n 10 "$ROOT/.build/Build/Products/Debug/Helix.app/Contents/MacOS/Helix" --snapshot "$OUT" >/dev/null 2>&1 || true
cd "$OUT"
files=( $(ls *-phone.png 2>/dev/null) )
n=${#files[@]}
[ "$n" -gt 0 ] || { echo "no shots"; exit 1; }
if [ "$n" -eq 1 ]; then cp "${files[0]}" sheet.png; else
  args=(); map=""
  for i in "${!files[@]}"; do args+=(-i "${files[$i]}"); map="$map[$i]"; done
  nice -n 10 ffmpeg -v error -y "${args[@]}" -filter_complex "${map}hstack=inputs=$n,scale=$((n*414)):-1" sheet.png
fi
echo "${files[*]}"
