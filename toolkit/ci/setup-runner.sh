#!/usr/bin/env bash
# GitHub Actions çalıştırıcısını (ubuntu-latest) video araçlarına hazırlar.
# Hata durumunda GitHub annotation üretir (log indirilemeyen ortamlarda da görünür).
#   bash toolkit/ci/setup-runner.sh [--whisper small|none] [--with-opus true|false] [--heavy true|false]
set -euo pipefail

WHISPER=small
WITH_OPUS=true
HEAVY=false
while [ $# -gt 0 ]; do
  case "$1" in
    --whisper) WHISPER="$2"; shift 2;;
    --with-opus) WITH_OPUS="$2"; shift 2;;
    --heavy) HEAVY="$2"; shift 2;;
    *) echo "::error::bilinmeyen arg: $1"; exit 2;;
  esac
done

WS="${GITHUB_WORKSPACE:-$PWD}"
TOOLS="${CI_TOOLS:-$WS/.ci-tools}"
mkdir -p "$TOOLS" "$TOOLS/src"

# Adım sarmalayıcı: hata olursa annotation + özet yazar, job'ı durdurur.
step() {
  local name="$1"; shift
  echo ""
  echo "== $name"
  local out rc=0
  out=$("$@" 2>&1) || rc=$?
  echo "$out" | tail -40
  if [ "$rc" -ne 0 ]; then
    echo "::error title=$name::$(echo "$out" | tail -12 | tr '\n' ' ')"
    { echo "### ❌ $name"; echo '```'; echo "$out" | tail -40; echo '```'; } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
    exit "$rc"
  fi
}

step "apt: ffmpeg, jq, yazı tipleri" bash -c 'sudo apt-get update -qq && sudo apt-get install -y -qq --no-install-recommends ffmpeg jq fonts-dejavu-core fonts-liberation fonts-noto-core >/dev/null && ffmpeg -hide_banner -version | head -1'
step "node sürümü" node --version
step "python sürümü" python3 --version

step "npm: remotion projesi" bash -c 'cd "'"$WS"'/remotion" && npm ci --no-audit --no-fund'
step "npm: hyperframes + ffmpeg-skill + playwright" bash -c 'npm i --no-audit --no-fund --prefix "'"$TOOLS"'/node" hyperframes@0.10.8 ffmpeg-skill@4.39.0 playwright@1.65.2 >/dev/null'

CHROME_SHELL=""
step "chrome-headless-shell (puppeteer cache)" bash -c '
  npx --yes @puppeteer/browsers install chrome-headless-shell@stable >/dev/null 2>&1 ||
  npx --yes @puppeteer/browsers install chrome-headless-shell@latest >/dev/null 2>&1 || true
  find "$HOME/.cache/puppeteer/chrome-headless-shell" -name chrome-headless-shell -type f 2>/dev/null | head -1'
CHROME_SHELL=$(find "$HOME/.cache/puppeteer/chrome-headless-shell" -name chrome-headless-shell -type f 2>/dev/null | head -1 || true)
[ -n "$CHROME_SHELL" ] && echo "headless-shell: $CHROME_SHELL"

step "remotion browser ensure" bash -c 'cd "'"$WS"'/remotion" && ./node_modules/.bin/remotion browser ensure'
step "playwright chromium" bash -c '"'"$TOOLS"'/node/node_modules/.bin/playwright install chromium >/dev/null 2>&1 || true'

if [ "$WITH_OPUS" = true ]; then
  step "opus-motion-library klon" bash -c '
    [ -d "'"$TOOLS"'/opus-motion-library/.git" ] || git clone -q --depth 1 https://github.com/GovinduSasanka/opus-motion-library.git "'"$TOOLS"'/opus-motion-library"'
  step "npm: opus bağımlılıkları" bash -c 'cd "'"$TOOLS"'/opus-motion-library" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund)'
fi

step "skill klonları" bash -c '
  cd "'"$TOOLS"'/src"
  clone() { [ -d "$2/.git" ] || git clone -q --depth 1 "https://github.com/$1.git" "$2"; }
  clone kajisho5/ffmpeg-skill ffmpeg-skill
  clone AgriciDaniel/claude-shorts claude-shorts
  clone kurbaitaev/ghost-editor ghost-editor
  cd claude-shorts/remotion && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund)'

# Hafif Python yığını (hızlı). --heavy true ise torch/demucs/rembg de kurulur (yavaş).
PY_LIGHT="faster-whisper yt-dlp opencv-contrib-python-headless numpy pillow matplotlib google-genai"
step "pip: temel python paketleri" bash -c 'python3 -m pip install --upgrade pip >/dev/null && python3 -m pip install -q --progress-bar off '"$PY_LIGHT"' && python3 -c "import faster_whisper, yt_dlp, cv2; print(\"ok faster_whisper, yt_dlp, cv2\")"'

if [ "$HEAVY" = true ]; then
  step "pip: torch (CPU) + demucs + rembg" bash -c '
    python3 -m pip install -q --progress-bar off torch torchaudio --index-url https://download.pytorch.org/whl/cpu
    python3 -m pip install -q --progress-bar off demucs soundfile rembg onnxruntime
    python3 -c "import torch, demucs; print(\"ok torch\", torch.__version__)"'
fi

if [ "$WHISPER" != "none" ]; then
  step "whisper modeli ($WHISPER)" bash -c '
    python3 -m pip install -q --progress-bar off huggingface_hub
    python3 - "$1" <<PY
import sys
from huggingface_hub import snapshot_download
name = {"small": "Systran/faster-whisper-small", "base": "Systran/faster-whisper-base",
        "medium": "Systran/faster-whisper-medium", "large": "Systran/faster-whisper-large-v3",
        "large-v3": "Systran/faster-whisper-large-v3"}[sys.argv[1]]
p = snapshot_download(repo_id=name, local_dir="/home/runner/.cache/whisper-models/" + sys.argv[1])
print("ok", p)
PY' bash "$WHISPER"
fi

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
  echo "- opus: $WITH_OPUS · ağır python: $HEAVY · whisper: $WHISPER"
} >> "$GITHUB_STEP_SUMMARY"
