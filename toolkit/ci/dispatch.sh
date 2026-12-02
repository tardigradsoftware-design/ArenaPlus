#!/usr/bin/env bash
# GitHub Actions'ta render tetikler ve sonucu indirir.
#   bash toolkit/ci/dispatch.sh remotion draft MyComp
#   bash toolkit/ci/dispatch.sh opus final stamp-slam --props '{"lines":["A","B"]}'
# Not: workflow_dispatch, workflow dosyası default branch'te (main) olduğu için çalışır.
set -euo pipefail

ENGINE="${1:?engine}"; QUALITY="${2:?quality}"; TARGET="${3:?target}"; shift 3
EXTRA_ARGS=()
while [ $# -gt 0 ]; do EXTRA_ARGS+=(--extra "$1"); shift; done

REPO="${GH_REPO:-tardigradsoftware-design/ArenaPlus}"
BRANCH="${GH_BRANCH:-main}"

echo "gönderiliyor: $ENGINE / $QUALITY / $TARGET ${EXTRA_ARGS[*]:-}"
gh workflow run video-render.yml --repo "$REPO" --ref "$BRANCH" \
  -f engine="$ENGINE" -f quality="$QUALITY" -f target="$TARGET" "${EXTRA_ARGS[@]}"

sleep 5
RUN_ID=$(gh run list --repo "$REPO" --workflow video-render.yml --limit 1 --json databaseId --jq '.[0].databaseId')
echo "run: $RUN_ID — bekleniyor"
gh run watch "$RUN_ID" --repo "$REPO" --exit-status

mkdir -p renders
gh run download "$RUN_ID" --repo "$REPO" --dir renders --name "video-${ENGINE}-${QUALITY}-${RUN_ID}" || true
ls -la renders
