#!/usr/bin/env bash
# GitHub Actions çalıştırıcısını (ubuntu-latest) video araçlarına hazırlar.
# Idempotent: tekrar çalıştırmak güvenli.
#   bash toolkit/ci/setup-runner.sh [--whisper small|large-v3|none] [--with-opus true|false]
set -euo pipefail

WHISPER=small
WITH_OPUS=true
while [ $# -gt 0 ]; do
  case "$1" in
    --whisper) WHISPER="$2"; shift 2;;
    --with-opus) WITH_OPUS="$2"; shift 2;;
    *) echo "bilinmeyen arg: $1" >&2; exit 2;;
  esac
done

log() { printf '\n== %s\n' "$*"; }
WS="${GITHUB_WORKSPACE:-$PWD}"
TOOLS="${CI_TOOLS:-$WS/.ci-tools}"
mkdir -p "$TOOLS" "$TOOLS/src"

log "Sistem paketleri (ffmpeg, jq, yazı tipleri)"
sudo apt-get update -qq
sudo apt-get install -y -qq --no-install-recommends ffmpeg jq fonts-dejavu-core fonts-liberation fonts-noto-core file >/dev/null
ffmpeg -hide_banner -version | head -1

log "Node $(node --version) · Python $(python3 --version | cut -d' ' -f2)"

log "Tarayıcılar: chrome-headless-shell (puppeteer/hyperframes) + Remotion + Playwright Chromium"
# HyperFrames kendi cache'inde (PUPPETEER_CACHE_DIR) chrome-headless-shell arıyor; oraya kuruyoruz.
npx --yes @puppeteer/browsers install chrome-headless-shell@stable >/dev/null 2>&1 || \
  npx --yes @puppeteer/browsers install chrome-headless-shell@latest >/dev/null 2>&1 || true
(cd "$WS/remotion" && npx --yes remotion browser ensure) || true
(cd "$WS" && npx --yes playwright install --with-deps chromium) || true
CHROME_SHELL=$(find "$HOME/.cache/puppeteer/chrome-headless-shell" -name chrome-headless-shell -type f 2>/dev/null | head -1)
[ -n "$CHROME_SHELL" ] && echo "headless-shell: $CHROME_SHELL"
ls -d "$HOME"/.cache/ms-playwright/* 2>/dev/null | head -5 || true

log "Node paketleri: Remotion projesi + HyperFrames + ffmpeg-skill + Opus Motion Library"
(cd "$WS/remotion" && npm ci --no-audit --no-fund)
npm i --no-audit --no-fund --prefix "$TOOLS/node" hyperframes@0.10.8 ffmpeg-skill@4.39.0 playwright@1.65.2 >/dev/null
if [ "$WITH_OPUS" = true ]; then
  if [ ! -d "$TOOLS/opus-motion-library/.git" ]; then
    git clone -q --depth 1 https://github.com/GovinduSasanka/opus-motion-library.git "$TOOLS/opus-motion-library"
  fi
  (cd "$TOOLS/opus-motion-library" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund))
fi

log "Skill repoları (ffmpeg-skill, claude-shorts, ghost-editor, hyperframes)"
clone() { [ -d "$TOOLS/src/$2/.git" ] || git clone -q --depth 1 "https://github.com/$1.git" "$TOOLS/src/$2"; }
clone kajisho5/ffmpeg-skill ffmpeg-skill
clone AgriciDaniel/claude-shorts claude-shorts
clone kurbaitaev/ghost-editor ghost-editor
clone heygen-com/hyperframes hyperframes
(cd "$TOOLS/src/claude-shorts/remotion" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund))

log "Python: whisper, faster-whisper, yt-dlp, demucs, rembg, opencv, google-genai"
python3 -m pip install --upgrade pip >/dev/null
python3 -m pip install -q --progress-bar off torch torchaudio --index-url https://download.pytorch.org/whl/cpu
python3 -m pip install -q --progress-bar off \
  faster-whisper openai-whisper "yt-dlp[default]" demucs soundfile rembg onnxruntime \
  opencv-contrib-python-headless numpy pillow matplotlib "absl-py~=2.3" google-genai
python3 -m pip install -q --progress-bar off --no-deps mediapipe || true
python3 - <<'PY'
import importlib
for m in ("faster_whisper", "whisper", "yt_dlp", "demucs", "cv2", "mediapipe"):
    try:
        importlib.import_module(m); print("ok  ", m)
    except Exception as e:
        print("WARN", m, type(e).__name__, e)
PY

log "Whisper modelleri (${WHISPER})"
mkdir -p "$HOME/.cache/whisper-models"
case "$WHISPER" in
  none) echo "atlandı";;
  small|base|medium|large|large-v3)
    python3 - "$WHISPER" <<'PY'
import sys
from huggingface_hub import snapshot_download
name = {"small": "Systran/faster-whisper-small", "base": "Systran/faster-whisper-base",
        "medium": "Systran/faster-whisper-medium", "large": "Systran/faster-whisper-large-v3",
        "large-v3": "Systran/faster-whisper-large-v3"}[sys.argv[1]]
p = snapshot_download(repo_id=name, local_dir=f"/home/runner/.cache/whisper-models/{sys.argv[1]}")
print("ok", p)
PY
    ;;
esac

log "Ortam"
{
  echo "CI_TOOLS=$TOOLS"
  echo "GHF_WHISPER_ROOT=$HOME/.cache/whisper-models"
  [ -n "$CHROME_SHELL" ] && echo "HYPERFRAMES_BROWSER_PATH=$CHROME_SHELL"
  [ -n "$CHROME_SHELL" ] && echo "PRODUCER_HEADLESS_SHELL_PATH=$CHROME_SHELL"
  [ -n "$CHROME_SHELL" ] && echo "PUPPETEER_EXECUTABLE_PATH=$CHROME_SHELL"
} >> "$GITHUB_ENV"
{
  echo "### Araçlar"
  echo "- ffmpeg: $(ffmpeg -hide_banner -version | head -1 | cut -d' ' -f3)"
  echo "- node: $(node --version) · python: $(python3 --version | cut -d' ' -f2)"
  echo "- chrome-headless-shell: ${CHROME_SHELL:-yok}"
  echo "- opus kütüphanesi: $WITH_OPUS"
  echo "- whisper: $WHISPER"
} >> "$GITHUB_STEP_SUMMARY"
