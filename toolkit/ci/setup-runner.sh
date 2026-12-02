#!/usr/bin/env bash
# GitHub Actions çalıştırıcısını (ubuntu-latest) video araçlarına hazırlar.
# Hata olursa GitHub annotation üretir (log indirilemeyen ortamlarda da görünür).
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

# --- aday fonksiyonlar (tırnak kaçışı sorunu olmasın diye bash -c yerine fonksiyon) ---
apt_deps() {
  sudo apt-get update -qq
  sudo apt-get install -y -qq --no-install-recommends ffmpeg jq fonts-dejavu-core fonts-liberation fonts-noto-core >/dev/null
  ffmpeg -hide_banner -version | head -1
}
npm_remotion() { (cd "$WS/remotion" && npm ci --no-audit --no-fund); }
npm_tools() { npm i --no-audit --no-fund --prefix "$TOOLS/node" hyperframes@0.10.8 ffmpeg-skill@4.39.0 playwright@1.65.2 >/dev/null; }
chrome_shell() {
  local found
  for rev in stable latest 134.0.6948.141 131.0.6778.204; do
    npx --yes @puppeteer/browsers install "chrome-headless-shell@$rev" >/dev/null 2>&1 || true
    found=$(find "$HOME/.cache/puppeteer" -name chrome-headless-shell -type f 2>/dev/null | head -1 || true)
    [ -n "$found" ] && { echo "$found"; return 0; }
  done
  # Playwright'ın chromium'u da headless shell olarak kullanılabilir
  found=$(find "$HOME/.cache/ms-playwright" -name chrome-headless-shell -type f 2>/dev/null | head -1 || true)
  [ -n "$found" ] && { echo "$found"; return 0; }
  found=$(find "$HOME/.cache/ms-playwright" -name chrome -type f -perm -u+x 2>/dev/null | head -1 || true)
  [ -n "$found" ] && { echo "$found"; return 0; }
  echo "headless-shell bulunamadı (aşağıdaki mesaja bak)" >&2
  return 0
}
remotion_browser() { (cd "$WS/remotion" && ./node_modules/.bin/remotion browser ensure); }
playwright_chromium() { "$TOOLS/node/node_modules/.bin/playwright" install chromium >/dev/null 2>&1 || true; }
opus_clone() {
  if [ -d "$TOOLS/opus-motion-library/.git" ]; then return 0; fi
  # Cache geri yüklemesi node_modules içeren boş bir dizin bırakabilir -> temizle
  [ -d "$TOOLS/opus-motion-library" ] && rm -rf "$TOOLS/opus-motion-library"
  git clone -q --depth 1 https://github.com/GovinduSasanka/opus-motion-library.git "$TOOLS/opus-motion-library"
}
opus_npm() { (cd "$TOOLS/opus-motion-library" && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund)); }
skill_clones() {
  cd "$TOOLS/src"
  clone() { [ -d "$2/.git" ] || git clone -q --depth 1 "https://github.com/$1.git" "$2"; }
  clone kajisho5/ffmpeg-skill ffmpeg-skill
  clone AgriciDaniel/claude-shorts claude-shorts
  clone kurbaitaev/ghost-editor ghost-editor
  (cd claude-shorts/remotion && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund))
}
pip_light() {
  python3 -m pip install --upgrade pip >/dev/null
  python3 -m pip install -q --progress-bar off faster-whisper yt-dlp opencv-contrib-python-headless numpy pillow matplotlib google-genai
  python3 -c "import faster_whisper, yt_dlp, cv2; print('ok faster_whisper, yt_dlp, cv2')"
}
pip_heavy() {
  python3 -m pip install -q --progress-bar off torch torchaudio --index-url https://download.pytorch.org/whl/cpu
  python3 -m pip install -q --progress-bar off demucs soundfile rembg onnxruntime
  python3 -c "import torch, demucs; print('ok torch', torch.__version__)"
}
whisper_model() {
  local model="${1:?model gerekli}"
  python3 -m pip install -q --progress-bar off huggingface_hub
  MODEL="$model" python3 - <<'PY'
import os
from huggingface_hub import snapshot_download
name = {"small": "Systran/faster-whisper-small", "base": "Systran/faster-whisper-base",
        "medium": "Systran/faster-whisper-medium", "large": "Systran/faster-whisper-large-v3",
        "large-v3": "Systran/faster-whisper-large-v3"}[os.environ["MODEL"]]
p = snapshot_download(repo_id=name, local_dir="/home/runner/.cache/whisper-models/" + os.environ["MODEL"])
print("ok", p)
PY
}

step "apt: ffmpeg, jq, yazı tipleri" apt_deps
step "node sürümü" node --version
step "python sürümü" python3 --version
step "npm: remotion projesi" npm_remotion
step "npm: hyperframes + ffmpeg-skill + playwright" npm_tools

CHROME_SHELL=""
echo "== chrome-headless-shell aranıyor"
CHROME_SHELL=$(chrome_shell || true)
[ -n "$CHROME_SHELL" ] && echo "headless-shell: $CHROME_SHELL"

step "remotion browser ensure" remotion_browser
step "playwright chromium" playwright_chromium

if [ "$WITH_OPUS" = true ]; then
  step "opus-motion-library klon" opus_clone
  [ -d "$TOOLS/opus-motion-library" ] || { echo "::error::opus klonu başarısız"; exit 1; }
  step "npm: opus bağımlılıkları" opus_npm
fi

step "skill klonları" skill_clones

step "pip: temel python paketleri" pip_light
if [ "$HEAVY" = true ]; then
  step "pip: torch (CPU) + demucs + rembg" pip_heavy
  step "ağır araçlar (SAM2, BiRefNet, whisper large-v3)" bash "$WS/toolkit/ci/setup-heavy.sh" --with-sam2 true --with-matte true
fi
[ "$WHISPER" != "none" ] && step "whisper modeli ($WHISPER)" whisper_model "$WHISPER"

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
