#!/usr/bin/env bash
# 构建：src/*.sh → bash-cli.sh（单文件分发产物，按文件名排序拼接）
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-$ROOT/bash-cli.sh}"
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
for f in "$ROOT"/src/*.sh; do cat "$f" >> "$TMP"; done
chmod +x "$TMP"
mv "$TMP" "$OUT"
echo "built: $OUT ($(wc -l < "$OUT") 行, $(wc -c < "$OUT") 字节)"
