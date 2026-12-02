#!/usr/bin/env bash
# ArenaPlus video toolkit — tek komutla (yeniden) kurulum. Tekrar çalıştırmak güvenli.
#   bash toolkit/install.sh
# Kurulanlar repo dışında durur (/home/user/video-tools, ~/.video-skill, ~/.claude/skills) ve
# oturumlar arasında silinebilir; o zaman bu betiği yeniden çalıştır. Ayrıntılar: toolkit/TOOLS.md
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TK="$REPO/toolkit"
VT=/home/user/video-tools
VENV=/home/user/.video-skill
S=/home/user/.claude/skills
SRC=$VT/src
step() { printf '\n== %s\n' "$*"; }

export NODE_EXTRA_CA_CERTS=/etc/ssl/certs/ca-certificates.crt PUPPETEER_SKIP_DOWNLOAD=1 PLAYWRIGHT_SKIP_BROWSER_DOWNLOAD=1
mkdir -p "$VT"/{bin,node,models,chromium/lib} "$SRC" "$S"

step "1/9 Node paketleri (ffmpeg 9, chromium 158, hyperframes, ffmpeg-skill, playwright)"
cp "$TK/node-package.json" "$VT/node/package.json"
(cd "$VT/node" && npm install --no-audit --no-fund --silent)
NM=$VT/node/node_modules
chmod +x "$NM/@seankit/ffmpeg-linux-x64/bin/ffmpeg" "$NM/@seankit/ffprobe-linux-x64/bin/ffprobe"
ln -sfn "$NM/@seankit/ffmpeg-linux-x64/bin/ffmpeg" "$VT/bin/ffmpeg"
ln -sfn "$NM/@seankit/ffprobe-linux-x64/bin/ffprobe" "$VT/bin/ffprobe"

step "2/9 Chromium (headless_shell) + NSS + wrapper"
if [ ! -x "$VT/chromium/chromium" ]; then
  node -e '
    const fs=require("fs"),zlib=require("zlib"),{pipeline}=require("stream/promises");
    const [src,dst]=process.argv.slice(1);
    (async()=>{for (const f of ["chromium","al2023.tar","fonts.tar","swiftshader.tar"])
      await pipeline(fs.createReadStream(`${src}/${f}.br`), zlib.createBrotliDecompress(), fs.createWriteStream(`${dst}/${f}`));})();' \
    "$NM/@sparticuz/chromium/bin" "$VT/chromium"
  cd "$VT/chromium" && chmod +x chromium && mkdir -p _al _fonts
  tar xf al2023.tar -C _al && tar xf swiftshader.tar -C . && tar xf fonts.tar -C _fonts
  cp _al/lib/libnss* _al/lib/libnspr4.so _al/lib/libplc4.so _al/lib/libplds4.so _al/lib/libsoftokn3.* _al/lib/libfreebl* lib/
  sudo mkdir -p /usr/local/share/fonts/open-sans && sudo cp _fonts/fonts/Open_Sans/*.ttf /usr/local/share/fonts/open-sans/
  rm -rf _al _fonts ./*.tar; cd "$REPO"
fi
install -m 755 "$TK/bin/chromium-headless-shell" "$VT/bin/chromium-headless-shell"

step "3/9 Sistem bağlantıları (PATH, /usr/local/bin, profile.d)"
sudo ln -sfn "$VT/bin/ffmpeg" /usr/local/bin/ffmpeg
sudo ln -sfn "$VT/bin/ffprobe" /usr/local/bin/ffprobe
sudo ln -sfn "$VT/bin/chromium-headless-shell" /usr/bin/chromium
echo "[ -f $TK/env.sh ] && . $TK/env.sh" | sudo tee /etc/profile.d/arenaplus-video.sh >/dev/null
# shellcheck source=/dev/null
. "$TK/env.sh"

step "4/9 Python venv: whisper, faster-whisper, yt-dlp, opencv, mediapipe, google-genai"
[ -x "$VENV/bin/python" ] || python3 -m venv "$VENV"
"$VENV/bin/pip" install -q -U pip wheel setuptools
"$VENV/bin/python" -c "import torch, whisper, faster_whisper, yt_dlp, cv2, mediapipe, google.genai, PIL" 2>/dev/null || {
  "$VENV/bin/pip" install -q --progress-bar off torch
  "$VENV/bin/pip" install -q --progress-bar off "yt-dlp[default]" openai-whisper faster-whisper pillow numpy \
    opencv-contrib-python-headless matplotlib "absl-py~=2.3" "sounddevice~=0.5" "flatbuffers~=25.9" certifi google-genai
  "$VENV/bin/pip" install -q --progress-bar off --no-deps mediapipe
  "$VENV/bin/pip" cache purge >/dev/null 2>&1 || true
}

step "5/9 Whisper modelleri (faster-whisper small int8 + openai-whisper .pt)"
M=$VT/models/faster-whisper-small
if [ ! -f "$M/model.bin" ]; then
  T=$(mktemp -d); mkdir -p "$M"
  for i in 0 1 2 3; do (cd "$T" && f=$(npm pack "@tabatajahoda/clapia-whisper-small-p$i@1.0.0" --silent | tail -1) && mkdir -p "x$i" && tar xzf "$f" -C "x$i"); done
  cat "$T"/x0/package/model.bin.part0 "$T"/x1/package/model.bin.part1 "$T"/x2/package/model.bin.part2 "$T"/x3/package/model.bin.part3 > "$M/model.bin"
  cp "$T"/x0/package/{config.json,preprocessor_config.json,tokenizer.json,vocabulary.json,LICENSE} "$M/"
  echo "$(cat "$T/x0/package/model.sha256")  $M/model.bin" | sha256sum -c --quiet
  rm -rf "$T"
fi
[ -f "$VT/models/whisper-small.pt" ] || "$VENV/bin/python" "$TK/ct2_to_openai_whisper.py" "$M" "$VT/models/whisper-small.pt"

step "6/9 Skill repoları"
clone() { [ -d "$SRC/$2/.git" ] || git clone -q --depth 1 "https://github.com/$1.git" "$SRC/$2"; }
clone kajisho5/ffmpeg-skill ffmpeg-skill
clone kurbaitaev/ghost-editor ghost-editor
clone AgriciDaniel/claude-shorts claude-shorts
clone iart-ai/motion-skills motion-skills
clone Barty-Bart/motion-graphics motion-graphics
clone mattypark/Motion-graphics-skill Motion-graphics-skill
clone CloudAI-X/threejs-skills threejs-skills
clone GovinduSasanka/opus-motion-library opus-motion-library
clone zhuyansen/awesome-claude-video-skills awesome-claude-video-skills
clone motionvideohq/awesome-opus-5-5-motion-design awesome-opus-5-5-motion-design
IART="tiktok-video-skills text-message-video-skills youtube-video-skills ecommerce-video-skills ad-video-skills data-animation-skills explainer-video-skills map-animation-skills web-animation-skills motion-design-skills kinetic-typography-skills freelance-motion-skills webgl-animation-skills manim-skills generative-illustration-skills javascript-animation-skills lower-thirds-skills b-roll-skills talking-head-skills"
for p in $IART; do clone "iart-ai/$p" "iart/$p"; done
HFV=$(node -p "require('$NM/hyperframes/package.json').version")
if [ ! -d "$SRC/hyperframes-v$HFV/skills" ]; then  # skill'ler CLI sürümüyle aynı etiketten
  git init -q "$SRC/hyperframes-v$HFV" && git -C "$SRC/hyperframes-v$HFV" remote add origin https://github.com/heygen-com/hyperframes.git
  git -C "$SRC/hyperframes-v$HFV" fetch -q --depth 1 origin tag "v$HFV" && git -C "$SRC/hyperframes-v$HFV" -c advice.detachedHead=false checkout -q "v$HFV"
fi

step "7/9 Skill'leri ~/.claude/skills altına yerleştir"
put() { [ -e "$S/$2" ] || cp -a "$1" "$S/$2"; }
(cd "$VT/node" && ./node_modules/.bin/ffmpeg-skill >/dev/null)                 # -> $S/ffmpeg-skill
for d in "$SRC"/threejs-skills/skills/* "$SRC"/motion-graphics/skills/* "$SRC/hyperframes-v$HFV"/skills/*; do put "$d" "$(basename "$d")"; done
put "$SRC/Motion-graphics-skill/skills/motion-video-director" motion-video-director
put "$SRC/ghost-editor" ghost-editor
if [ ! -d "$S/shorts" ]; then                                                     # claude-shorts install.sh (rsync yok)
  mkdir -p "$S/shorts"/{scripts,references,remotion}
  cp "$SRC/claude-shorts/SKILL.md" "$S/shorts/"; cp "$SRC"/claude-shorts/scripts/*.{sh,py} "$S/shorts/scripts/"; chmod +x "$S"/shorts/scripts/*
  cp "$SRC"/claude-shorts/references/*.md "$S/shorts/references/" 2>/dev/null || true
  (cd "$SRC/claude-shorts/remotion" && tar --exclude=node_modules --exclude=.remotion -cf - .) | (cd "$S/shorts/remotion" && tar xf -)
fi
for p in $IART; do for d in "$SRC/iart/$p"/skills/*; do b=$(basename "$d"); t=$b
  case "$p/$b" in tiktok-video-skills/lower-thirds) t=tiktok-lower-thirds;; webgl-animation-skills/threejs-animation) t=webgl-threejs-animation;; esac
  if [ ! -e "$S/$t" ]; then cp -a "$d" "$S/$t"; [ "$t" = "$b" ] || sed -i "0,/^name: $b\$/s//name: $t/" "$S/$t/SKILL.md"; fi
done; done
[ -d "$VT/opus-motion-library" ] || cp -a "$SRC/opus-motion-library" "$VT/opus-motion-library"
if [ ! -d "$S/opus-motion" ]; then
  cp -a "$VT/opus-motion-library/.claude/skills/opus-motion" "$S/opus-motion"
  python3 - "$S/opus-motion/SKILL.md" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read(); m = re.match(r'(---\n.*?\n---\n)', s, re.S)
note = ("\n> **Bu makinede:** kütüphane `/home/user/video-tools/opus-motion-library` içinde kurulu. Aşağıdaki tüm "
        "`node cli/mgl.mjs ...` komutlarını önce `cd /home/user/video-tools/opus-motion-library` yaparak çalıştır. "
        "2 çekirdek var: render'larda `--concurrency 2` ver.\n")
open(p, 'w').write(s[:m.end()] + note + s[m.end():])
PY
fi

step "8/9 Remotion projeleri: npm + yerel Chromium + Google Fonts aynası"
(cd "$S/shorts/remotion" && npm install --no-audit --no-fund --silent)
(cd "$VT/opus-motion-library" && npm install --no-audit --no-fund --silent)
(cd "$REPO/remotion" && npm install --no-audit --no-fund --silent)
node "$TK/remotion-browser.mjs" "$REPO/remotion" "$S/shorts/remotion" "$VT/opus-motion-library"
node "$TK/playwright-browser.mjs" "$VT/node"
node "$TK/gfonts-mirror.mjs" prefetch "$VT/opus-motion-library" | tail -1

step "9/9 Kontroller"
ffmpeg -hide_banner -version | head -1
"$VT/bin/chromium-headless-shell" --version
python3 -c "import whisper, faster_whisper, yt_dlp; print('python ok: whisper', whisper.__version__, '| faster-whisper', faster_whisper.__version__, '| yt-dlp', yt_dlp.version.__version__)"
(cd "$VT/node" && ./node_modules/.bin/ffmpeg-skill doctor --json | python3 -c "import json,sys; d=json.load(sys.stdin); print('ffmpeg-skill doctor ok:', d['ok'])")
echo "skill sayısı: $(ls "$S" | wc -l)"
echo "Bitti. Yeni shell aç ya da: source $TK/env.sh"
