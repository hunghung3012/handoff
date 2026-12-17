#!/usr/bin/env bash
# Cài phụ thuộc cho cả monorepo (macOS/Linux).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
for c in node uv flutter; do command -v $c >/dev/null || { echo "Thiếu $c"; exit 1; }; done
command -v pnpm >/dev/null || corepack enable
(cd "$root/services/estimator" && uv sync)
# vision đo thật (MEASURER=moge) hoặc model tường (WALL_ASSESSOR=vit, B6) cần torch
if grep -qsE '^(MEASURER=moge|WALL_ASSESSOR=vit)' "$root/services/vision/.env"; then
  (cd "$root/services/vision" && uv sync --extra ml)
else
  (cd "$root/services/vision" && uv sync)
fi
(cd "$root/services/gateway" && pnpm install)
(cd "$root/apps/mobile" && flutter pub get)
(cd "$root/services/assistant" && uv sync)
for s in gateway estimator vision assistant; do [ -f "$root/services/$s/.env" ] || cp "$root/services/$s/.env.example" "$root/services/$s/.env"; done
echo "Xong. Chạy ./scripts/dev.sh"
