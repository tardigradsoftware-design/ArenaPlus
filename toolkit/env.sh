# ArenaPlus video toolkit — ortam değişkenleri
# toolkit/install.sh bu dosyayı /etc/profile.d/arenaplus-video.sh üzerinden her login shell'e bağlar.
# Elle kullanmak için:  source toolkit/env.sh

export VIDEO_TOOLS="${VIDEO_TOOLS:-/home/user/video-tools}"      # binary'ler, chromium, repo klonları, modeller
export VIDEO_VENV="${VIDEO_VENV:-/home/user/.video-skill}"       # Python venv (whisper, faster-whisper, yt-dlp, opencv, mediapipe)
export VIDEO_SKILLS="${VIDEO_SKILLS:-/home/user/.claude/skills}" # kurulu agent skill'leri

case ":$PATH:" in
  *":$VIDEO_VENV/bin:"*) ;;
  *) PATH="$VIDEO_VENV/bin:$VIDEO_TOOLS/bin:$PATH" ;;
esac
export PATH

# Sandbox, GitHub trafiğini kendi CA'sıyla imzalıyor: Node/Python sistem CA paketini kullansın
export NODE_EXTRA_CA_CERTS="${NODE_EXTRA_CA_CERTS:-/etc/ssl/certs/ca-certificates.crt}"
export REQUESTS_CA_BUNDLE="${REQUESTS_CA_BUNDLE:-/etc/ssl/certs/ca-certificates.crt}"
export SSL_CERT_FILE="${SSL_CERT_FILE:-/etc/ssl/certs/ca-certificates.crt}"

# Headless tarayıcı: Chrome indirilemiyor (googleapis engelli) -> @sparticuz/chromium 158 (headless_shell)
export CHROMIUM_HEADLESS_SHELL="$VIDEO_TOOLS/bin/chromium-headless-shell"
export HYPERFRAMES_BROWSER_PATH="$CHROMIUM_HEADLESS_SHELL"
export PRODUCER_HEADLESS_SHELL_PATH="$CHROMIUM_HEADLESS_SHELL"
export PUPPETEER_EXECUTABLE_PATH="$CHROMIUM_HEADLESS_SHELL"
export PUPPETEER_SKIP_DOWNLOAD=1
# Remotion env okumuyor: projeye bir kez `node toolkit/remotion-browser.mjs <proje>` (install.sh yapıyor)
export PLAYWRIGHT_BROWSERS_PATH="$VIDEO_TOOLS/ms-playwright"     # `node toolkit/playwright-browser.mjs <proje>`
export PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
# Google Fonts (fonts.gstatic.com / googleapis) engelli -> yerel ayna (toolkit/gfonts-mirror.mjs, wrapper başlatır)
export GFONTS_PORT=47443
export GFONTS_DIR="$VIDEO_TOOLS/gfonts"

# Whisper: Hugging Face / OpenAI CDN erişilemez -> yerel modeller
export WHISPER_MODELS="$VIDEO_TOOLS/models"
export FASTER_WHISPER_MODEL="${FASTER_WHISPER_MODEL:-$WHISPER_MODELS/faster-whisper-small}"   # faster-whisper: --model "$FASTER_WHISPER_MODEL"
export WHISPER_PT="${WHISPER_PT:-$WHISPER_MODELS/whisper-small.pt}"                              # openai-whisper CLI: --model "$WHISPER_PT"
export FFMPEG_SKILL_ASR_ENGINE="${FFMPEG_SKILL_ASR_ENGINE:-faster-whisper}"
export FFMPEG_SKILL_ASR_MODEL="${FFMPEG_SKILL_ASR_MODEL:-$FASTER_WHISPER_MODEL}"
export HF_HUB_OFFLINE=1

# ffmpeg-skill script yolu (python3 "$FFS/probe.py" ...)
export FFS="$VIDEO_SKILLS/ffmpeg-skill/scripts"
