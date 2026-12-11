#!/usr/bin/env bash
# Cài phụ thuộc cho cả monorepo (macOS/Linux).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
for c in node uv flutter; do command -v $c >/dev/null || { echo "Thiếu $c"; exit 1; }; done
command -v pnpm >/dev/null || corepack enable
(cd "$root/services/estimator" && uv sync)
(cd "$root/services/vision" && uv sync)
(cd "$root/services/gateway" && pnpm install)
(cd "$root/apps/mobile" && flutter pub get)
for s in gateway estimator vision; do [ -f "$root/services/$s/.env" ] || cp "$root/services/$s/.env.example" "$root/services/$s/.env"; done
echo "Xong. Chạy ./scripts/dev.sh"
