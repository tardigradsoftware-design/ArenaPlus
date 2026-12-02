#!/usr/bin/env bash
# Render çıktısını iki yere yazar:
#  1) branch'e küçük önizleme (contact sheet JPG + künye) -> git fetch ile okunabilir
#  2) final kalitede: GitHub Release'e MP4 (tarayıcıdan indirilebilir)
#   bash toolkit/ci/publish.sh <engine> <quality> <target>
set -euo pipefail
ENGINE="$1"; QUALITY="$2"; TARGET="$3"
WS="${GITHUB_WORKSPACE:-$PWD}"
OUT="$WS/renders"
BRANCH="${GITHUB_REF_NAME:-${GITHUB_REF#refs/heads/}}"

git config --global user.name "arena-ci" >/dev/null
git config --global user.email "arena-ci@users.noreply.github.com" >/dev/null

echo "== önizleme hazırlanıyor"
mkdir -p "$OUT/_preview"
for f in "$OUT"/*.mp4 "$OUT"/*.webm "$OUT"/*.mov; do
  [ -f "$f" ] || continue
  b=$(basename "$f"); stem="${b%.*}"
  ffprobe -v error -show_entries format=duration,size,bit_rate -show_entries stream=codec_name,width,height,r_frame_rate \
    -of default=nw=1 "$f" > "$OUT/_preview/$stem.json" 2>/dev/null || true
  ffmpeg -v error -y -i "$f" -vf "fps=1/2,scale=320:-2,tile=4x2" -frames:v 1 "$OUT/_preview/$stem.jpg" 2>/dev/null || \
  ffmpeg -v error -y -i "$f" -vf "select='not(mod(n\,100))',scale=320:-2,tile=4x2" -frames:v 1 "$OUT/_preview/$stem.jpg" 2>/dev/null || true
done

echo "== branch'e önizleme yazılıyor: renders/preview/"
STAMP="renders/preview/${ENGINE}-${QUALITY}-${TARGET}"
mkdir -p "$STAMP"
cp -r "$OUT/_preview/." "$STAMP/" 2>/dev/null || true
cp "$OUT"/*.json "$STAMP/" 2>/dev/null || true
cp "$WS/render.log" "$STAMP/render.log" 2>/dev/null || true
cp "$WS/setup.log" "$STAMP/setup.log" 2>/dev/null || true
git add -f "$STAMP" >/dev/null 2>&1 || true
if git diff --cached --quiet; then
  echo "değişiklik yok"
else
  git commit -q -m "render önizleme: $ENGINE/$QUALITY/$TARGET" || true
  git push -q origin "HEAD:$BRANCH" || echo "::warning::push başarısız"
fi

if [ "$QUALITY" = "final" ]; then
  echo "== release'e yükleniyor"
  TAG="renders/$ENGINE-$TARGET"
  MP4=$(ls "$OUT"/*.mp4 2>/dev/null | head -1 || true)
  if [ -n "$MP4" ]; then
    gh release create "$TAG" "$MP4" --title "$ENGINE · $TARGET" --notes "Otomatik render: $ENGINE / $QUALITY / $TARGET" --clobber || \
      gh release upload "$TAG" "$MP4" --clobber || echo "::warning::release yüklemesi başarısız"
  fi
fi
