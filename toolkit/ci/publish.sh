#!/usr/bin/env bash
# Render çıktısını yayınlar:
#  1) her iş için ayrı branch: renders/<slug>  (önizleme JPG + künye + günlükler)
#  2) final kalitede: GitHub Release'e MP4
#   bash toolkit/ci/publish.sh <engine> <quality> <target>
set -euo pipefail
ENGINE="$1"; QUALITY="$2"; TARGET="$3"
WS="${GITHUB_WORKSPACE:-$PWD}"
OUT="$WS/renders"

# gh CLI, Actions'ta GITHUB_TOKEN'ı okumaz; açıkça veriyoruz.
export GH_TOKEN="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
export GITHUB_REPOSITORY="${GITHUB_REPOSITORY:-}"
exec > >(tee -a "$WS/publish.log") 2>&1
git config --global user.name "arena-ci" >/dev/null
git config --global user.email "arena-ci@users.noreply.github.com" >/dev/null

SLUG=$(printf '%s-%s-%s' "$ENGINE" "$QUALITY" "$TARGET" | tr -c 'A-Za-z0-9._-' '-' | cut -c1-70)
[ -z "$SLUG" ] && SLUG=render
BR="renders/$SLUG"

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

STAGE="$OUT/_publish"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -r "$OUT/_preview/." "$STAGE/" 2>/dev/null || true
for j in "$OUT"/*.json; do [ -f "$j" ] && cp "$j" "$STAGE/" 2>/dev/null; done
cp "$WS/render.log" "$STAGE/render.log" 2>/dev/null || true
cp "$WS/setup.log" "$STAGE/setup.log" 2>/dev/null || true
cp "$WS/publish.log" "$STAGE/publish.log" 2>/dev/null || true
echo "== branch'e yazılıyor: $BR"

# Ayrı branch'e push: paralel işler birbiriyle çakışmaz.
rm -rf "$WS/.publish-wt"
git worktree add -q --detach "$WS/.publish-wt" HEAD 2>/dev/null || {
  mkdir -p "$WS/.publish-wt"; git -C "$WS/.publish-wt" init -q;
}
cd "$WS/.publish-wt"
git checkout -q --orphan "publish-$SLUG" 2>/dev/null || true
git rm -rq --cached . >/dev/null 2>&1 || true
find . -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} + 2>/dev/null || true
cp -r "$STAGE/." . 2>/dev/null || true
git add -A >/dev/null 2>&1 || true
if git diff --cached --quiet; then
  echo "değişiklik yok"
else
  git -c user.name=arena-ci -c user.email=arena-ci@users.noreply.github.com commit -q -m "render: $ENGINE/$QUALITY/$TARGET" || true
  git push -q -f origin "HEAD:refs/heads/$BR" && echo "push ok: $BR" || echo "::warning::push başarısız ($BR)"
fi

if [ "$QUALITY" = "final" ]; then
  echo "== release'e yükleniyor"
  TAG="renders/$SLUG"
  MP4=$(ls "$OUT"/*.mp4 2>/dev/null | head -1 || true)
  if [ -n "$MP4" ]; then
    if gh release create "$TAG" "$MP4" --repo "$GITHUB_REPOSITORY" --title "$ENGINE · $TARGET" \
         --notes "Otomatik render: $ENGINE / $QUALITY / $TARGET" --clobber 2>&1; then
      echo "release oluşturuldu: $TAG"
    elif gh release upload "$TAG" "$MP4" --repo "$GITHUB_REPOSITORY" --clobber 2>&1; then
      echo "release güncellendi: $TAG"
    else
      echo "::warning::release yüklemesi başarısız (token yetkisi olabilir)"
    fi
  fi
fi

# Release sonucunu da günlüğe yazıp branch'i güncelle
cp "$WS/publish.log" "$STAGE/publish.log" 2>/dev/null || true
if [ -n "$(git -C "$WS/.publish-wt" status --porcelain 2>/dev/null)" ]; then
  git -C "$WS/.publish-wt" add -A >/dev/null 2>&1 || true
  git -C "$WS/.publish-wt" -c user.name=arena-ci -c user.email=arena-ci@users.noreply.github.com commit -q -m "render: $ENGINE/$QUALITY/$TARGET (günlük)" || true
  git -C "$WS/.publish-wt" push -q -f origin "HEAD:refs/heads/$BR" || true
fi
