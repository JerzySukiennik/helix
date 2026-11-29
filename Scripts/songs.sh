#!/bin/bash
# Prepares songs for Helix from the Blend library: every stem becomes a mono AAC file small enough for the iPhone. Usage: Scripts/songs.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$HOME/Music/Blend/Library"
OUT="$ROOT/Media/Songs"
SONGS=(
  "Michael Jackson - Billie Jean"
  "Michael Jackson - Smooth Criminal"
  "Daft Punk - Get Lucky"
  "Earth, Wind & Fire - September"
  "Bee Gees - Stayin' Alive"
  "Electric Light Orchestra - Mr. Blue Sky"
  "Phil Collins - In the Air Tonight"
  "Hans Zimmer - Time"
  "Jamiroquai - Virtual Insanity"
  "ACDC - Back in Black"
  "Gzowo Labs - Moon Mission"
  "Wham! - Last Christmas"
)
mkdir -p "$OUT"
for name in "${SONGS[@]}"; do
  src="$LIB/$name"
  slug="$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]' | sed -E "s/[^a-z0-9]+/-/g; s/^-+|-+$//g")"
  dst="$OUT/$slug"
  [ -d "$src" ] || { echo "missing: $name" >&2; continue; }
  mkdir -p "$dst"
  for stem in vocals drums bass other; do
    [ -f "$dst/$stem.m4a" ] && continue
    nice -n 10 ffmpeg -v error -y -threads 1 -i "$src/$stem.m4a" -ac 1 -ar 48000 -c:a aac -b:a 96k "$dst/$stem.m4a"
  done
  if [ ! -f "$dst/mix.m4a" ]; then
    nice -n 10 ffmpeg -v error -y -threads 1 -i "$src/vocals.m4a" -i "$src/drums.m4a" -i "$src/bass.m4a" -i "$src/other.m4a" \
      -filter_complex "amix=inputs=4:normalize=0,alimiter=limit=0.97" -ac 2 -ar 48000 -c:a aac -b:a 160k "$dst/mix.m4a"
  fi
  cp "$src/meta.json" "$dst/meta.json"
  [ -f "$src/beats.json" ] && cp "$src/beats.json" "$dst/beats.json"
  [ -f "$src/cover.jpg" ] && sips -Z 600 "$src/cover.jpg" --out "$dst/cover.jpg" >/dev/null 2>&1
  echo "ok: $slug"
done
du -sh "$OUT"
