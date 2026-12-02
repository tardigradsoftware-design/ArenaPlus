#!/usr/bin/env bash
# GitHub Actions'ta video renderı. engine: remotion | hyperframes | opus | shorts | transcribe
# Kalite: draft (onay öncesi, en düşük) | final (teslim)
#   bash toolkit/ci/render.sh <engine> <quality> <hedef> [ek arglar...]
# Örnekler:
#   bash toolkit/ci/render.sh remotion draft MyComp
#   bash toolkit/ci/render.sh hyperframes draft videos/intro
#   bash toolkit/ci/render.sh opus draft stamp-slam --props '{"lines":["A","B"]}'
set -euo pipefail

ENGINE="$1"; QUALITY="$2"; TARGET="$3"; shift 3 || true
WS="${GITHUB_WORKSPACE:-$PWD}"
OUT_DIR="${OUT_DIR:-$WS/renders}"
TOOLS="${CI_TOOLS:-$WS/.ci-tools}"
mkdir -p "$OUT_DIR"

case "$QUALITY" in
  draft)
    R_SCALE=0.25; R_CRF=32; R_JPEG=40; R_CONC=4
    HF_QUALITY=draft; HF_FPS=15; HF_CRF=32; HF_WORKERS=2
    OPUS_SIZE=540x960; OPUS_FPS=12; OPUS_CONC=$(nproc 2>/dev/null || echo 2)
    ;;
  final)
    R_SCALE=1; R_CRF=18; R_JPEG=95; R_CONC=4
    HF_QUALITY=delivery; HF_FPS=30; HF_CRF=18; HF_WORKERS=2
    OPUS_SIZE=""; OPUS_FPS=30; OPUS_CONC=$(nproc 2>/dev/null || echo 2)
    ;;
  *) echo "quality: draft|final olmalı" >&2; exit 2;;
esac

echo "engine=$ENGINE kalite=$QUALITY hedef=$TARGET"
RENDER_OUT=""

case "$ENGINE" in
  remotion)
    cd "$WS/remotion"
    RENDER_OUT="$OUT_DIR/${TARGET}-${QUALITY}.mp4"
    ./node_modules/.bin/remotion render "$TARGET" "$RENDER_OUT" \
      --scale="$R_SCALE" --crf="$R_CRF" --jpeg-quality="$R_JPEG" \
      --concurrency="$R_CONC" --log=info --overwrite "$@"
    ;;
  hyperframes)
    cd "$WS"
    RENDER_OUT="$OUT_DIR/$(basename "$TARGET")-${QUALITY}.mp4"
    "$TOOLS/node/node_modules/.bin/hyperframes" render "$TARGET" \
      -o "$RENDER_OUT" --quality "$HF_QUALITY" --fps "$HF_FPS" --crf "$HF_CRF" --workers "$HF_WORKERS" --quiet "$@"
    ;;
  opus)
    cd "$TOOLS/opus-motion-library"
    RENDER_OUT="$OUT_DIR/${TARGET}-${QUALITY}.mp4"
    ARGS=(--format "${OPUS_FORMAT:-portrait}" --concurrency "$OPUS_CONC" --fps "$OPUS_FPS" --out "$RENDER_OUT")
    [ -n "$OPUS_SIZE" ] && ARGS+=(--size "$OPUS_SIZE")
    node cli/mgl.mjs render "$TARGET" "${ARGS[@]}" "$@"
    ;;
  shorts)
    cd "$WS"
    RENDER_OUT="$OUT_DIR/shorts-${QUALITY}.mp4"
    bash toolkit/ci/shorts.sh "$RENDER_OUT" "$@"
    ;;
  transcribe)
    SRC="${1:-media/source}"
    RENDER_OUT="$OUT_DIR/transcript.json"
    python3 "$TOOLS/src/claude-shorts/scripts/transcribe.py" "$SRC" --output "$RENDER_OUT" \
      --model "${GHF_WHISPER_ROOT:-$HOME/.cache/whisper-models}/small"
    ;;
  download)
    # yt-dlp: CI'da YouTube erişilebilir (sandbox'ta engelli)
    URL="${1:?url gerekli}"
    mkdir -p "$OUT_DIR/media"
    RENDER_OUT="$OUT_DIR/media/source.mp4"
    yt-dlp --no-playlist -f "bv*+ba/b" --merge-output-format mp4 -o "$RENDER_OUT" "$URL"
    ;;
  ffmpeg)
    # Genel ffmpeg-skill çıktısı: script stdout'u RENDER_OUT olarak raporlanır
    bash "$TARGET" "$@"
    ;;
  *) echo "bilinmeyen engine: $ENGINE" >&2; exit 2;;
esac

[ -n "$RENDER_OUT" ] && { echo "RENDER_OUT=$RENDER_OUT"; ls -la "$RENDER_OUT"; }
