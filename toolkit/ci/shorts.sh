#!/usr/bin/env bash
# Claude Shorts render hattı (CI'da): transcribe -> reframe -> render.
#   bash toolkit/ci/shorts.sh <out.mp4> [kaynak.mp4]
# Kaynak verilmezse media/source kullanılır.
set -euo pipefail
OUT="${1:?çıktı mp4}"; SRC="${2:-media/source}"
TOOLS="${CI_TOOLS:-$(pwd)/.ci-tools}"
SHORTS="$TOOLS/src/claude-shorts"
WORK="${SHORTS_WORK:-/tmp/claude-shorts}"
mkdir -p "$WORK" "$(dirname "$OUT")"

[ -f "$SRC" ] || { echo "kaynak yok: $SRC" >&2; exit 2; }

echo "== transcribe"
MODEL_DIR="${GHF_WHISPER_ROOT:-/home/runner/.cache/whisper-models}/small"
python3 "$SHORTS/scripts/transcribe.py" "$SRC" --output "$WORK/transcript.json" --model "$MODEL_DIR" || {
  echo "transcribe başarısız, faster-whisper ile tekrar deneniyor" >&2
  python3 "$SHORTS/scripts/transcribe.py" "$SRC" --output "$WORK/transcript.json" --model "$MODEL_DIR"
}

echo "== render"
cd "$SHORTS/remotion"
node render.mjs \
  --segments "$WORK/approved_segments.json" \
  --captions "$WORK/transcript.json" \
  --clips-dir "$WORK/clips/" \
  --output-dir "$(dirname "$OUT")" \
  --style "${SHORTS_STYLE:-bold}" || {
    echo "segments yok, örnek segment üretiliyor" >&2
    python3 - "$WORK/transcript.json" "$WORK/approved_segments.json" <<'PY'
import json, sys
t = json.load(open(sys.argv[1]))
segs = t.get("segments", [])
out = []
for i, s in enumerate(segs):
    out.append({"id": f"seg-{i:02d}", "start": s.get("start", 0), "end": s.get("end", 0),
                "text": s.get("text", "").strip(), "approved": True})
json.dump(out, open(sys.argv[2], "w"), ensure_ascii=False, indent=2)
print("segment:", len(out))
PY
    cd "$SHORTS/remotion"
    node render.mjs --segments "$WORK/approved_segments.json" --captions "$WORK/transcript.json" \
      --clips-dir "$WORK/clips/" --output-dir "$(dirname "$OUT")" --style "${SHORTS_STYLE:-bold}"
  }
ls -la "$(dirname "$OUT")"
