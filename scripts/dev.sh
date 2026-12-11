#!/usr/bin/env bash
# Bật 3 service backend (Ctrl+C tắt hết). Flutter chạy riêng: cd apps/mobile && flutter run -d chrome
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
trap 'kill 0' EXIT
(cd "$root/services/estimator" && uv run uvicorn estimator.main:app --reload --port 8001) &
(cd "$root/services/vision" && uv run uvicorn vision.main:app --reload --port 8002) &
(cd "$root/services/gateway" && pnpm dev) &
wait
