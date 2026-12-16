#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
(cd "$root/services/estimator" && uv run pytest -q)
(cd "$root/services/vision" && uv run pytest -q)
(cd "$root/services/assistant" && uv run pytest -q)
(cd "$root/services/gateway" && pnpm typecheck && pnpm test)
(cd "$root/apps/mobile" && flutter analyze && flutter test)
echo "Tất cả test xanh."
