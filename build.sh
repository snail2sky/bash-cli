#!/usr/bin/env bash
# 构建：src/*.sh → bash-cli.sh（单文件分发产物，按文件名排序拼接）
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-$ROOT/bash-cli.sh}"
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
VER="$(cat "$ROOT/VERSION" 2>/dev/null || echo "dev")"
for f in "$ROOT"/src/*.sh; do cat "$f" >> "$TMP"; done
# 注入版本号（占位符替换，保证产物可复现）
sed -i.bak "s|__BASH_CLI_VERSION__|${VER}|g" "$TMP" && rm -f "${TMP}.bak"
chmod 755 "$TMP"
mv "$TMP" "$OUT"
echo "built: $OUT (v${VER}, $(wc -l < "$OUT") 行, $(wc -c < "$OUT") 字节)"
