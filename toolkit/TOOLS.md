# Video araçları — kurulum ve kullanım

Kurulum (eksikse ya da yeni oturumda): `bash toolkit/install.sh` · Ortam: `source toolkit/env.sh` (login shell'de otomatik).
Kural: video işlerinde bu araçların `SKILL.md` akışları ve script'leri kullanılır, doğaçlama yapılmaz.

| # | Araç | Yer | Nasıl |
|---|------|-----|-------|
| 01 | yt-dlp | venv `~/.video-skill` | `yt-dlp URL` (YouTube bu sandbox'tan erişilemez) |
| 02 | Whisper | venv | openai-whisper: `whisper a.wav --model "$WHISPER_PT"` · faster-whisper: `--model "$FASTER_WHISPER_MODEL"` (small) |
| 03 | FFmpeg Skill | `~/.claude/skills/ffmpeg-skill` | `python3 "$FFS/probe.py" …` (probe → edit → check → verify); FFmpeg 9.0.2 |
| 04 | Remotion 4.0.548 | `remotion/` (bu repo) | `cd remotion && npx remotion render <id>`; 14 resmi skill `remotion/.agents/skills` |
| 05 | HyperFrames 0.10.8 | CLI `hyperframes`, 9 skill | `hyperframes init x --non-interactive` → `hyperframes render` |
| 06 | Ghost Editor | `~/.claude/skills/ghost-editor` | `SKILL.md`; whisper için `--model "$WHISPER_PT"` |
| 07 | Claude Shorts | `~/.claude/skills/shorts` | `SKILL.md`; `transcribe.py … --model "$FASTER_WHISPER_MODEL"`; `render.mjs`'i `remotion/` içinden çalıştır |
| 08 | Motion Skills (iart-ai) | 19 paketin 56 skill'i | `lower-thirds` ↔ `tiktok-lower-thirds`, `webgl-threejs-animation` diye ayrıldı |
| 09 | Motion Graphics | `explainer-*`, `motion-broll`, `object-separation`, `sound-effects` | Playwright gerekirse projede `npm i playwright` + `node toolkit/playwright-browser.mjs .` |
| 10 | Motion Editor | `motion-video-director` | `bash scripts/preflight.sh`; npm kütüphaneleri proje klasörüne |
| 11 | Three.js Skills | `threejs-*` (13) | referans skill'ler |
| 12 | Awesome Claude Video Skills | `$VIDEO_TOOLS/src/awesome-claude-video-skills` | liste (referans) |
| – | Opus Motion Library | `$VIDEO_TOOLS/opus-motion-library`, skill `opus-motion` | `node cli/mgl.mjs render <id> --concurrency 2 --out x.mp4` |
| – | Awesome Opus 5.5 Motion | `$VIDEO_TOOLS/src/awesome-opus-5-5-motion-design` | prompt/örnek koleksiyonu |

## Sandbox uyarlamaları
- **Chromium**: Chrome indirilemiyor → `@sparticuz/chromium` 158 (`$CHROMIUM_HEADLESS_SHELL`). Yeni Remotion projesi: `node toolkit/remotion-browser.mjs <proje>`.
- **Google Fonts** engelli → `toolkit/gfonts-mirror.mjs` @fontsource'tan sunar (wrapper otomatik başlatır).
- **Whisper ağırlıkları** engelli → npm'deki CTranslate2 small (sha256 doğrulandı); `.pt` sürümü `ct2_to_openai_whisper.py` ile üretildi.

## Kısıtlar
- YouTube, Mixkit (ghost-editor müzik/SFX kütüphanesi), Hugging Face, demucs/SAM2/RVM ağırlıkları indirilemez → dosyaları kullanıcı verir (yükleme / Google Drive).
- GPU yok, 2 çekirdek, 3.8 GB RAM: Whisper `small`, render'larda düşük eşzamanlılık.
- API anahtarı isteyenler (opsiyonel): ghost-editor `GEMINI_API_KEY` (B-roll kontrolü), ElevenLabs, Pexels/Pixabay/Freesound.


## GitHub Actions'ta render (asıl üretim ortamı)
Bu sandbox'ta GPU yok ve 2 çekirdek var; **render'lar GitHub çalıştırıcısında** yapılır.

| Ne | Nerede |
|-----|--------|
| Workflow | `.github/workflows/video-render.yml` (push + `workflow_dispatch`) |
| İstek dosyası | `toolkit/ci/request.json` → `jobs: [{engine, quality, target, props, source_url}]` |
| Motorlar | `remotion`, `hyperframes`, `opus`, `shorts`, `transcribe` |
| Kalite | `draft` (onay öncesi) · `final` (teslim) |
| Kurulum | `toolkit/ci/setup-runner.sh` (ffmpeg, chrome-headless-shell, opus, whisper) |
| Render | `toolkit/ci/render.sh` (kalite profilleri) |
| Yayın | `toolkit/ci/publish.sh` → her iş `renders/<slug>` branch'ine; final → GitHub Release |

### Kalite profilleri (hız için)
| | draft | final |
|---|---|---|
| Remotion | `--scale 0.25 --crf 32 --jpeg-quality 40` (480x270) | `--scale 1 --crf 18 --jpeg-quality 95` |
| HyperFrames | `--quality draft --fps 15 --crf 32` | `--quality delivery --fps 30 --crf 18` |
| Opus | `--size 540x960 --fps 12` | `--fps 30` tam boy |

**Kural:** push ile tetiklenen render'lar her zaman `draft` üretir. `final` için ya
`workflow_dispatch` (elle onay) kullanılır ya da commit mesajına `render:final` yazılır. Taslaklar `renders/<slug>` branch'indeki
contact-sheet JPG olarak gelir; onaydan sonra final render + Release yapılır.

### Kaynak medya
`source_url` ile indirilir (curl). YouTube bu sandbox'tan engelli; dosyaları
Google Drive / Notion üzerinden ya da doğrudan URL ile ver.
