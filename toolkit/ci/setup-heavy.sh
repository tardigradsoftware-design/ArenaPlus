#!/usr/bin/env bash
# GitHub Actions'ta ağır/gereksiz-gpu gerektiren araçların kurulumu.
# Sandbox'ta kurulamayanlar (Hugging Face ağı engelli, 2 çekirdek, GPU yok) burada kurulur:
#   - SAM2 (nesne ayırma, CPU tiny)
#   - BiRefNet person matte (ghost-editor)
#   - Demucs (ses/müzik ayırma), RVC / voice enhance, film LUT'ları
#   - faster-whisper large-v3 (teslim kalitesi transkripsiyon)
#   - yt-dlp (YouTube: sandbox'ta engelli, CI'da erişilebilir)
#
#   bash toolkit/ci/setup-heavy.sh [--with-matte true] [--with-sam2 true]
#
# Ağırlıklar ~/.cache altına iner (actions/cache ile saklanır).
set -euo pipefail

WITH_MATTE=true
WITH_SAM2=true
while [ $# -gt 0 ]; do
  case "$1" in
    --with-matte) WITH_MATTE="$2"; shift 2;;
    --with-sam2) WITH_SAM2="$2"; shift 2;;
    *) echo "::error::bilinmeyen arg: $1"; exit 2;;
  esac
done

WS="${GITHUB_WORKSPACE:-$PWD}"
TOOLS="${CI_TOOLS:-$WS/.ci-tools}"
GE="$TOOLS/src/ghost-editor"
log() { printf '\n== %s\n' "$*"; }

log "python: torch (CPU) + demucs + rembg + transformers"
python3 -m pip install -q --progress-bar off torch torchaudio --index-url https://download.pytorch.org/whl/cpu
python3 -m pip install -q --progress-bar off demucs soundfile rembg onnxruntime transformers timm kornia einops safetensors
python3 -c "import torch, demucs, rembg, transformers; print('ok torch', torch.__version__)"

log "faster-whisper large-v3 (teslim transkripsiyonu)"
python3 -m pip install -q --progress-bar off huggingface_hub
python3 - <<'PY'
from huggingface_hub import snapshot_download
p = snapshot_download(repo_id="Systran/faster-whisper-large-v3",
                      local_dir="/home/runner/.cache/whisper-models/large-v3")
print("ok", p)
PY

if [ "$WITH_SAM2" = true ]; then
  log "SAM2 (CPU tiny) — nesne ayırma"
  python3 - <<'PY'
from huggingface_hub import snapshot_download
p = snapshot_download(repo_id="facebook/sam2.1-hiera-tiny",
                      local_dir="/home/runner/.cache/huggingface/sam2.1-hiera-tiny")
print("ok", p)
PY
fi

if [ "$WITH_MATTE" = true ] && [ -d "$GE" ]; then
  log "ghost-editor: BiRefNet matte venv"
  bash "$GE/scripts/setup_matte.sh" || echo "::warning::matte kurulumu başarısız (opsiyonel)"
fi

log "yt-dlp kontrol"
yt-dlp --version

{
  echo "### Ağır araçlar"
  echo "- torch (CPU), demucs, rembg, transformers"
  echo "- faster-whisper large-v3: $HOME/.cache/whisper-models/large-v3"
  echo "- SAM2 tiny: $HOME/.cache/huggingface/sam2.1-hiera-tiny"
  echo "- yt-dlp: $(yt-dlp --version)"
} >> "$GITHUB_STEP_SUMMARY"
