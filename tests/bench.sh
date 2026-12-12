#!/usr/bin/env bash
# 性能基准：启动开销（零 fork 计时：EPOCHREALTIME，需 bash 5+）
# 阈值可用 BENCH_LIMIT_MS 覆盖；默认 80ms（弱 CPU 本机），CI(x64) 建议 40ms
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIMIT_MS=${BENCH_LIMIT_MS:-80}
N=${BENCH_N:-20}
W="$(mktemp -d "${TMPDIR:-/tmp}/bench.XXXXXX")"; trap 'rm -rf "$W"' EXIT
cp "$ROOT/bash-cli.sh" "$W/" || exit 1
cd "$W" || exit 1
chmod +x bash-cli.sh
./bash-cli.sh init app.sh >/dev/null 2>&1
./bash-cli.sh add hello --main-script app.sh >/dev/null 2>&1
bench() {
    local label="$1"; shift
    local s e total=0 i
    for ((i=0;i<N;i++)); do
        s=$EPOCHREALTIME; "$@" >/dev/null 2>&1; e=$EPOCHREALTIME
        total=$(( total + ( ${e/./} - ${s/./} ) / 1000 ))   # 微秒→毫秒
    done
    local avg=$((total/N))
    if (( avg <= LIMIT_MS )); then printf '  \033[32m✓\033[0m %-24s %3dms (阈值 %dms)\n' "$label" "$avg" "$LIMIT_MS"; return 0
    else printf '  \033[31m✗\033[0m %-24s %3dms 超阈值 %dms\n' "$label" "$avg" "$LIMIT_MS"; return 1; fi
}
echo "═══ 性能基准 (n=$N, 阈值 ${LIMIT_MS}ms) ═══"
fail=0
bench "app.sh --help" ./app.sh --help || fail=1
bench "app.sh hello --name x" ./app.sh hello --name x || fail=1
bench "bash-cli.sh --help" ./bash-cli.sh --help || fail=1
(( fail )) && { echo "  性能回退"; exit 1; }
echo "  全部达标"
