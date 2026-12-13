#!/usr/bin/env bash
# ============================================================
# bash-cli 测试套件（自包含，零外部依赖）
# 运行: bash tests/run-tests.sh        或  ./tests/run-tests.sh
# 退出码: 0 = 全过; 非0 = 有失败
# ============================================================
set -uo pipefail
export CLI_LANG=en   # 测试断言固定英文，避免 locale 差异

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRAMEWORK="$ROOT_DIR/bash-cli.sh"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/bash-cli-tests.XXXXXX")" && pwd -P)"   # 物理路径，避免 macOS TMPDIR 尾斜杠产生 //
trap 'rm -rf "$WORK"' EXIT

PASS=0
FAIL=0
CURRENT=""
FAILED_CASES=()

# ---------- 断言原语 ----------
begin() { CURRENT="$1"; }

ok() { PASS=$((PASS + 1)); }

nok() {
    FAIL=$((FAIL + 1))
    FAILED_CASES+=("$CURRENT :: $1")
    printf '  \033[31m✗\033[0m %s\n' "$1"
}

assert_eq() { # <期望> <实际> <说明>
    if [[ "$1" == "$2" ]]; then ok; else nok "$3 (期望=[$1] 实际=[$2])"; fi
}

assert_rc() { # <期望rc> <实际rc> <说明>
    if [[ "$1" -eq "$2" ]]; then ok; else nok "$3 (期望rc=$1 实际rc=$2)"; fi
}

assert_contains() { # <haystack> <needle> <说明>
    if [[ "$1" == *"$2"* ]]; then ok; else nok "$3 (未包含 [$2])"; fi
}

assert_not_contains() {
    if [[ "$1" != *"$2"* ]]; then ok; else nok "$3 (不应包含 [$2])"; fi
}

# 运行命令，捕获 stdout+stderr 与 rc
run() { # <输出变量前缀> <命令...>
    local __outvar="$1"; shift
    local out rc
    out="$("$@" 2>&1)"; rc=$?
    printf -v "$__outvar" '%s' "$out"
    RUN_RC=$rc
}

strip_ansi() { sed -E 's/\x1b\[[0-9;]*m//g'; }

# ---------- 夹具：新建一个示例项目 ----------
fixture() { # <目录名>
    local d="$WORK/$1"
    mkdir -p "$d"
    cp "$FRAMEWORK" "$d/bash-cli.sh"
    chmod +x "$d/bash-cli.sh"
    ( cd "$d" && ./bash-cli.sh init app.sh >/dev/null 2>&1 && ./bash-cli.sh add greet --main-script app.sh >/dev/null 2>&1 && ./bash-cli.sh add user --main-script app.sh >/dev/null 2>&1 && ./bash-cli.sh add user.add --main-script app.sh >/dev/null 2>&1 )
    cat > "$d/commands/greet.sh" <<'EOF'
#!/bin/bash
cli_greet_func() {
    echo "name=[$(cli_get_flag name)] force=[$(cli_get_flag force)] mode=[$(cli_get_flag mode)] verbose=[$(cli_get_flag verbose)] pos=[$*]"
}
cli_register_command "greet" "cli_greet_func" "打招呼" "长描述" "app.sh greet"
cli_register_flag "greet" "name"  "n" ""       "名字"     "string" "true"
cli_register_flag "greet" "force" "f" "false"  "强制"     "bool"   "false"
cli_register_flag "greet" "mode"  "m" "normal" "模式"     "string" "false"
EOF
    cat > "$d/commands/user.add.sh" <<'EOF'
#!/bin/bash
cli_user_add_func() { echo "user.add ran"; }
cli_register_command "user.add" "cli_user_add_func" "加用户" "长描述" "app.sh user.add"
EOF
    echo "$d"
}

echo "═══ bash-cli 测试套件 ═══"
echo "  框架: $FRAMEWORK"
echo "  工作区: $WORK"

# ============ 1. 生成器：init / add ============
begin "生成器 init"
P=$(fixture t1)
[[ -f "$P/app.sh" ]]; ok
[[ -x "$P/app.sh" ]] && ok || nok "主脚本可执行"
[[ -f "$P/commands/root.sh" ]]; ok
assert_contains "$(strip_ansi < <(cd "$P" && ./app.sh --help))" "USAGE" "init 后帮助可用"

begin "生成器 add"
assert_contains "$(cat "$P/app.sh")" "commands/greet.sh" "add 自动追加 source 行"
assert_contains "$(cat "$P/app.sh")" "commands/user.add.sh" "add 支持子命令文件"

# ============ 2. 帮助系统 ============
begin "帮助输出"
run OUT bash -c "cd '$P' && ./app.sh --help"
H="$(echo "$OUT" | strip_ansi)"
assert_rc 0 "$RUN_RC" "--help 退出码0"
assert_contains "$H" "USAGE" "含 USAGE"
assert_contains "$H" "AVAILABLE COMMANDS" "含命令列表"
assert_contains "$H" "greet" "列出 greet"
assert_contains "$H" "user" "列出顶层命令 user（子命令在 user --help 内）"

begin "命令帮助"
run OUT bash -c "cd '$P' && ./app.sh greet --help"
H="$(echo "$OUT" | strip_ansi)"
assert_contains "$H" "--name" "显示命令 flags"
assert_contains "$H" "required" "标注必填"

# ============ 3. 长 flag 解析 ============
begin "长 flag"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice"
assert_contains "$OUT" "name=[alice]" "空格分隔形式"
run OUT bash -c "cd '$P' && ./app.sh greet --name=alice"
assert_contains "$OUT" "name=[alice]" "等号形式"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice --force"
assert_contains "$OUT" "force=[true]" "布尔 flag 无值为 true"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice --force=false"
assert_contains "$OUT" "force=[false]" "布尔 flag 显式 false"

# ============ 4. 短 flag 解析 ============
begin "短 flag"
run OUT bash -c "cd '$P' && ./app.sh greet -n bob"
assert_contains "$OUT" "name=[bob]" "-n val"
run OUT bash -c "cd '$P' && ./app.sh greet -n=bob"
assert_contains "$OUT" "name=[bob]" "-n=val（修复项）"
run OUT bash -c "cd '$P' && ./app.sh greet -n bob -f"
assert_contains "$OUT" "force=[true]" "短布尔 -f"

# ============ 5. 默认值 ============
begin "默认值"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice"
assert_contains "$OUT" "mode=[normal]" "未指定走默认值"

# ============ 6. 错误处理 ============
begin "错误处理"
run OUT bash -c "cd '$P' && ./app.sh greet"
assert_rc 2 "$RUN_RC" "缺必填 → rc2(用法错误)"
assert_contains "$(echo "$OUT" | strip_ansi)" "Required flag" "缺必填有提示"

run OUT bash -c "cd '$P' && ./app.sh greet --name alice --bogus x"
assert_rc 2 "$RUN_RC" "未知 flag → rc2(用法错误)"
assert_contains "$(echo "$OUT" | strip_ansi)" "Unknown flag" "未知 flag 提示"

run OUT bash -c "cd '$P' && ./app.sh greet --name"
assert_rc 2 "$RUN_RC" "flag 缺值 → rc2(用法错误)"
assert_contains "$(echo "$OUT" | strip_ansi)" "requires a value" "缺值提示"

run OUT bash -c "cd '$P' && ./app.sh greet --name alice --force=maybe"
assert_rc 2 "$RUN_RC" "bool 非法值 → rc2(用法错误)"

# ============ 7. 位置参数 / -- 分隔 ============
begin "位置参数"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice extra1 extra2"
assert_contains "$OUT" "pos=[extra1 extra2]" "多余参数作位置参数"
run OUT bash -c "cd '$P' && ./app.sh greet --name alice -- -x --y"
assert_contains "$OUT" "pos=[-x --y]" "-- 之后不解析为 flag"

# ============ 8. 多级子命令 ============
begin "子命令"
run OUT bash -c "cd '$P' && ./app.sh user.add"
assert_contains "$OUT" "user.add ran" "user.add 分发正确"
run OUT bash -c "cd '$P' && ./app.sh user.add --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "USAGE" "子命令帮助"

# ============ 9. 全局 flag 任意位置（修复项） ============
begin "全局 flag 位置"
run OUT bash -c "cd '$P' && ./app.sh --verbose greet --name bob"
assert_rc 0 "$RUN_RC" "全局 flag 在命令前 rc0"
assert_contains "$OUT" "name=[bob]" "全局 flag 在命令前仍能解析命令"
assert_contains "$OUT" "verbose=[true]" "全局 flag 生效"
run OUT bash -c "cd '$P' && ./app.sh greet --name bob --verbose"
assert_contains "$OUT" "verbose=[true]" "全局 flag 在命令后"

# ============ 10. help 子命令（修复项） ============
begin "help 子命令"
run OUT bash -c "cd '$P' && ./app.sh help greet"
assert_rc 0 "$RUN_RC" "help greet rc0"
assert_contains "$(echo "$OUT" | strip_ansi)" "--name" "help greet 显示该命令 flags"

# ============ 11. 未知命令建议 / CLI_STRICT（修复项） ============
begin "未知命令"
run OUT bash -c "cd '$P' && ./app.sh gret"
assert_contains "$(echo "$OUT" | strip_ansi)" "Did you mean 'greet'" "typo 给出建议"
run OUT bash -c "cd '$P' && CLI_STRICT=1 ./app.sh gret"
assert_rc 2 "$RUN_RC" "CLI_STRICT=1 未知命令 rc2(用法错误)"
run OUT bash -c "cd '$P' && ./app.sh notes.txt"
assert_contains "$(echo "$OUT" | strip_ansi)" "Unexpected positional" "普通位置参数不误报建议"

# ============ 12. bundle 打包一致性（关键回归） ============
begin "bundle 打包"
run OUT bash -c "cd '$P' && ./bash-cli.sh bundle app.sh"
BUNDLE="$(find "$P" -maxdepth 1 -name '*bundled*.sh' -print -quit 2>/dev/null)"
[[ -n "$BUNDLE" ]]; ok
chmod +x "$BUNDLE" 2>/dev/null

run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") greet --name alice --force"
assert_rc 0 "$RUN_RC" "打包版长flag rc0"
assert_contains "$OUT" "name=[alice]" "打包版长flag解析"
assert_contains "$OUT" "force=[true]" "打包版布尔flag解析"
run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") greet -n=bob"
assert_contains "$OUT" "name=[bob]" "打包版短flag等号解析"
run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") greet"
assert_rc 2 "$RUN_RC" "打包版缺必填 rc2(用法错误)"
run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") user.add"
assert_contains "$OUT" "user.add ran" "打包版子命令分发"
run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") help greet"
assert_contains "$(echo "$OUT" | strip_ansi)" "USAGE" "打包版 help 子命令"
run OUT bash -c "cd '$P' && ./$(basename "$BUNDLE") --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "AVAILABLE COMMANDS" "打包版帮助含命令表"

begin "bundle 路径无关性"
mkdir -p "$WORK/elsewhere"
cp "$BUNDLE" "$WORK/elsewhere/"
run OUT bash -c "cd '$WORK/elsewhere' && ./$(basename "$BUNDLE") greet --name zed"
assert_rc 0 "$RUN_RC" "异地运行 rc0"
assert_contains "$OUT" "name=[zed]" "异地运行解析正常"
# 源版目录被移动/删除后打包版仍可用（真正单文件）
mv "$P" "$P.moved"
run OUT bash -c "cd '$WORK/elsewhere' && ./$(basename "$BUNDLE") greet --name zed2"
assert_contains "$OUT" "name=[zed2]" "源目录改名后打包版仍可用"
mv "$P.moved" "$P"

# ============ 13. 退出码透传 ============
begin "退出码透传"
cat > "$P/commands/fail.sh" <<'EOF'
#!/bin/bash
cli_fail_func() { return 3; }
cli_register_command "fail" "cli_fail_func" "失败" "长描述" "app.sh fail"
EOF
# 保持 source 在 cli_run 之前
# 纯 bash/awk 实现，避免依赖 python3（alpine 等精简环境）
awk 'BEGIN{done=0} /cli_run "\$@"/ && !done {print "source \"$(dirname \"$0\")/commands/fail.sh\""; done=1} {print}' \
    "$P/app.sh" > "$P/app.sh.tmp" && mv "$P/app.sh.tmp" "$P/app.sh" && chmod +x "$P/app.sh"
run OUT bash -c "cd '$P' && ./app.sh fail"
assert_rc 3 "$RUN_RC" "命令函数 return 3 → 进程 rc3"

# ============ 14. 语法与静态检查 ============
begin "语法检查"
for f in "$FRAMEWORK" "$ROOT_DIR/tests/run-tests.sh"; do
    bash -n "$f"; assert_rc 0 "$?" "bash -n $(basename "$f")"
done


# ============ 15. 退出码契约 / NO_COLOR ============
begin "退出码契约"
run OUT bash -c "cd '$P' && ./app.sh greet --bogus"
assert_rc 2 "$RUN_RC" "用法错误统一 rc=2"
run OUT bash -c "cd '$P' && ./app.sh greet --name a"
assert_rc 0 "$RUN_RC" "成功 rc=0"

begin "NO_COLOR"
run OUT bash -c "cd '$P' && NO_COLOR=1 ./app.sh greet --help"
assert_not_contains "$OUT" $'\033[' "NO_COLOR=1 时不输出 ANSI 颜色码"
run OUT bash -c "cd '$P' && ./app.sh greet --help"
assert_contains "$OUT" $'\033[' "默认输出彩色（未设置 NO_COLOR）"


# ============ 16. Golden-file 契约测试（帮助输出快照）============
begin "golden 快照"
GOLDEN_DIR="$ROOT_DIR/tests/golden"
golden_check() { # <快照名> <命令...>
    local name="$1"; shift
    local actual
    # 快照忽略版本号（避免每次发版都要重生成）
    actual="$("$@" 2>&1 | strip_ansi | sed -E 's/v[0-9]+\.[0-9]+\.[0-9]+/vX.Y.Z/g')"
    local file="$GOLDEN_DIR/$name.txt"
    if [[ "${GOLDEN_UPDATE:-0}" == "1" ]]; then
        printf '%s\n' "$actual" > "$file"; ok; return
    fi
    if [[ ! -f "$file" ]]; then nok "缺少快照 $name.txt（用 GOLDEN_UPDATE=1 生成）"; return; fi
    if [[ "$actual" == "$(cat "$file")" ]]; then ok
    else
        nok "快照不一致: $name.txt"
        diff <(printf '%s\n' "$actual") "$file" | head -5
    fi
}
golden_check "generator-help" bash "$FRAMEWORK" --help
run OUT bash -c "cd '$P' && NO_COLOR=1 ./app.sh --help"
assert_contains "$OUT" "AVAILABLE COMMANDS" "root 帮助含命令表（NO_COLOR）"
golden_check "app-root-help" env NO_COLOR=1 bash -c "cd '$P' && ./app.sh --help"
golden_check "app-greet-help" env NO_COLOR=1 bash -c "cd '$P' && ./app.sh greet --help"


# ============ 17. add 的主脚本路径形式（BSD/GNU 兼容回归）============
begin "add 路径形式"
P2=$(fixture t2)
run OUT bash -c "cd '$P2' && ./bash-cli.sh add p1 --main-script ./app.sh"
run OUT bash -c "cd '$P2' && ./bash-cli.sh add p2 --main-script '$P2/app.sh'"
L1=$(grep -c 'commands/p1.sh' "$P2/app.sh")
L2=$(grep -c 'commands/p2.sh' "$P2/app.sh")
assert_eq 1 "$L1" "相对 ./ 形式生成正确 source 行"
assert_eq 1 "$L2" "绝对路径形式生成正确 source 行"
run OUT bash -c "cd '$P2' && ./app.sh p1"
assert_contains "$OUT" "Executing command: p1" "生成后可运行（相对）"
run OUT bash -c "cd '$P2' && ./app.sh p2"
assert_contains "$OUT" "Executing command: p2" "生成后可运行（绝对）"


# ============ 18. 颜色转义不得以字面量泄漏 ============
begin "颜色转义"
run OUT bash -c "cd '$P' && ./app.sh greet --help"
assert_not_contains "$OUT" '033[' "帮助输出不含字面量 033[（ANSI-C 引用回归）"
assert_contains "$OUT" $'\033[' "彩色模式输出真实 ESC 序列"
run OUT bash -c "cd '$P' && NO_COLOR=1 ./app.sh greet --help"
assert_not_contains "$OUT" $'\033[' "NO_COLOR 下无任何 ESC"
run OUT bash -c "cd '$P' && ./app.sh --help"
assert_not_contains "$OUT" '033[' "根帮助同样无字面量泄漏"


# ============ 19. 版本号 ============
begin "版本号"
run OUT bash "$FRAMEWORK" --version
assert_rc 0 "$RUN_RC" "bash-cli.sh --version rc0"
assert_contains "$OUT" "bash-cli.sh " "输出工具名与版本"
run OUT bash "$FRAMEWORK" -V
assert_contains "$OUT" "bash-cli.sh " "-V 短形式"
run OUT bash -c "cd '$P' && ./app.sh --version"
assert_contains "$OUT" "app.sh 0.1.0 (bash-cli " "生成项目 --version 含自身版本与框架版本"
run OUT bash -c "cd '$P' && ./app.sh -V"
assert_contains "$OUT" "app.sh 0.1.0" "生成项目 -V"


# ============ 20. PATH 调用 init 应自包含 ============
begin "PATH 调用 init"
PATHBIN="$WORK/pathbin"; mkdir -p "$PATHBIN"
cp "$FRAMEWORK" "$PATHBIN/bash-cli.sh"; chmod 755 "$PATHBIN/bash-cli.sh"
PROJ="$WORK/pathproj"; mkdir -p "$PROJ"
run OUT bash -c "cd '$PROJ' && PATH=\"$PATHBIN:\$PATH\" bash-cli.sh init pcli.sh"
assert_contains "$OUT" "Created main CLI script" "PATH 下 init 成功"
[[ -f "$PROJ/bash-cli.sh" ]] && ok || nok "框架已拷入项目目录"
[[ -x "$PROJ/pcli.sh" ]] && ok || nok "生成的主脚本可执行"
run OUT bash -c "cd '$PROJ' && ./pcli.sh --version"
assert_contains "$OUT" "pcli.sh 0.1.0 (bash-cli " "PATH 生成的项目可运行且报版本"
run OUT bash -c "cd '$PROJ' && ./pcli.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "USAGE" "PATH 生成的项目帮助正常"


# ============ 21. 只加子命令时父命令自动补建（子命令不能"隐身"）============
begin "子命令可见性"
P3=$(fixture t3); rm -f "$P3"/commands/user.sh "$P3"/commands/user.add.sh
bash -c "cd '$P3' && ./bash-cli.sh add user.add --main-script app.sh" >/dev/null 2>&1
[[ -f "$P3/commands/user.sh" ]] && ok || nok "自动创建父命令文件 commands/user.sh"
grep -E '^source ' "$P3/app.sh" | grep -qF 'commands/user.sh' && ok || nok "父命令 source 行已插入（不被示例注释干扰）"
run OUT bash -c "cd '$P3' && ./app.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "user" "根帮助列出父命令 user"
run OUT bash -c "cd '$P3' && ./app.sh user --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "add" "user --help 列出子命令 add"
run OUT bash -c "cd '$P3' && ./app.sh user.add"
assert_contains "$OUT" "Executing command: user.add" "子命令可直接执行"


# ============ 22. 孤儿子命令可见性 + upgrade ============
begin "孤儿命令可见性"
P4=$(fixture t4)
# 制造孤儿：删父命令文件与其 source 行
rm -f "$P4/commands/user.sh"
grep -v 'commands/user\.sh' "$P4/app.sh" > "$P4/app.tmp" && mv "$P4/app.tmp" "$P4/app.sh"
chmod +x "$P4/app.sh"
run OUT bash -c "cd '$P4' && ./app.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "user.add" "父命令缺失时子命令仍可见"
assert_contains "$(echo "$OUT" | strip_ansi)" "parent command missing" "并标注父命令缺失"

begin "upgrade 刷新项目框架"
P5=$(fixture t5)
# 可移植改写（BSD/GNU 通吃）：awk 重写后恢复可执行位
awk '{ gsub(/CLI_BASH_CLI_VERSION="[^"]*"/, "CLI_BASH_CLI_VERSION=\"0.0.9\""); print }' \
    "$P5/bash-cli.sh" > "$P5/bash-cli.sh.tmp" && mv "$P5/bash-cli.sh.tmp" "$P5/bash-cli.sh" && chmod 755 "$P5/bash-cli.sh"
run OUT bash -c "cd '$P5' && ./bash-cli.sh --version"
assert_contains "$OUT" "0.0.9" "升级前为旧版本"
run OUT bash -c "cd '$P5' && bash '$FRAMEWORK' upgrade app.sh"
assert_rc 0 "$RUN_RC" "upgrade rc0"
run OUT bash -c "cd '$P5' && ./bash-cli.sh --version"
assert_contains "$OUT" "bash-cli.sh " "升级后版本可用"
assert_not_contains "$OUT" "0.0.9" "旧版本号已被替换"
ls "$P5"/bash-cli.sh.bak.* >/dev/null 2>&1 && ok || nok "旧框架已备份"
run OUT bash -c "cd '$P5' && ./app.sh greet --name x"
assert_contains "$OUT" "name=[x]" "升级后项目功能正常"


# ============ 23. 生成器帮助 / 空命令提示 ============
begin "生成器帮助完整"
run OUT bash "$FRAMEWORK" --help
H="$(echo "$OUT" | strip_ansi)"
assert_contains "$H" "-V, --version" "生成器帮助列出 -V"
assert_contains "$H" "version" "生成器帮助列出 version 命令"
assert_contains "$H" "upgrade" "生成器帮助列出 upgrade"

begin "空命令提示"
P6="$WORK/t6"; mkdir -p "$P6"; cp "$FRAMEWORK" "$P6/bash-cli.sh"; chmod 755 "$P6/bash-cli.sh"
run OUT bash -c "cd '$P6' && ./bash-cli.sh init c.sh"
run OUT bash -c "cd '$P6' && ./c.sh --help"
H="$(echo "$OUT" | strip_ansi)"
# 标题是 "AVAILABLE COMMANDS:"（英文 locale 下）
if [[ "$H" == *"AVAILABLE COMMANDS"* || "$H" == *"可用命令"* ]]; then ok; else nok "空项目仍显示命令区块标题"; fi
assert_contains "$H" "no commands yet" "空项目给出添加提示"


# ============ 24. 目录内 add 自动探测主脚本（不被框架副本干扰）============
begin "add 自动探测"
P7=$(fixture t7)
run OUT bash -c "cd '$P7' && ./bash-cli.sh add autocommand"
assert_contains "$OUT" "Auto-detected main script: app.sh" "自动探测到 app.sh（未把框架副本当候选）"
grep -E '^source ' "$P7/app.sh" | grep -qF 'commands/autocommand.sh' && ok || nok "source 行已插入"
run OUT bash -c "cd '$P7' && ./app.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "autocommand" "新命令在根帮助可见"
run OUT bash -c "cd '$P7' && ./app.sh autocommand"
assert_contains "$OUT" "Executing command: autocommand" "新命令可执行"


# ============ 25. 无后缀主脚本 + 子目录拒绝 ============
begin "无后缀主脚本"
P8="$WORK/t8"; mkdir -p "$P8"; cp "$FRAMEWORK" "$P8/bash-cli.sh"; chmod 755 "$P8/bash-cli.sh"
run OUT bash -c "cd '$P8' && ./bash-cli.sh init mycli"       # 无 .sh 后缀
assert_rc 0 "$RUN_RC" "init 生成无后缀主脚本"
run OUT bash -c "cd '$P8' && ./bash-cli.sh add user"
assert_contains "$OUT" "Auto-detected main script: mycli" "自动探测无后缀主脚本"
grep -E '^source ' "$P8/mycli" | grep -qF 'commands/user.sh' && ok || nok "source 行已插入无后缀主脚本"
run OUT bash -c "cd '$P8' && ./mycli --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "user" "无后缀项目根帮助可见 user"
run OUT bash -c "cd '$P8' && ./mycli user"
assert_contains "$OUT" "Executing command: user" "无后缀项目命令可执行"

begin "init 拒绝子目录"
P9="$WORK/t9"; mkdir -p "$P9/sub"; cp "$FRAMEWORK" "$P9/bash-cli.sh"; chmod 755 "$P9/bash-cli.sh"
run OUT bash -c "cd '$P9' && ./bash-cli.sh init sub/mycli.sh"
assert_rc 2 "$RUN_RC" "子目录 init 返回 rc2"
assert_contains "$(echo "$OUT" | strip_ansi)" "只支持在当前目录" "给出明确指引"


# ============ 26. cobra 对标能力（别名/隐藏/绑定/校验/互斥/分组）============
begin "别名"
P10=$(fixture t10)
cat > "$P10/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "name=[$(cli_get_flag name)]"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_flag "greet" "name" "n" "" "名字" "string" "true"
cli_register_alias "hi" "greet"
CEOF
run OUT bash -c "cd '$P10' && ./app.sh hi --name bob"
assert_rc 0 "$RUN_RC" "别名 hi → greet rc0"
assert_contains "$OUT" "name=[bob]" "别名转发参数"
run OUT bash -c "cd '$P10' && ./app.sh --help"
assert_not_contains "$(echo "$OUT" | strip_ansi)" "  hi  " "别名不出现在命令列表"

begin "隐藏命令/flag"
P11=$(fixture t11)
cat > "$P11/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "ok"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_flag "greet" "secret" "" "x" "隐藏flag" "string" "false"
cli_hide_flag "greet" "secret"
cli_register_command "hidden" "cli_greet_func" "隐藏命令" "" "app.sh hidden"
cli_hide_command "hidden"
CEOF
run OUT bash -c "cd '$P11' && ./app.sh --help"
assert_not_contains "$(echo "$OUT" | strip_ansi)" "hidden" "隐藏命令不显示"
run OUT bash -c "cd '$P11' && ./app.sh greet --help"
assert_not_contains "$(echo "$OUT" | strip_ansi)" "secret" "隐藏 flag 不显示"
run OUT bash -c "cd '$P11' && ./app.sh hidden"
assert_contains "$OUT" "ok" "隐藏命令仍可执行"

begin "环境变量绑定"
P12=$(fixture t12)
cat > "$P12/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "env=[$(cli_get_flag env)]"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_flag "greet" "env" "e" "dev" "环境" "string" "false"
cli_bind_env "greet" "env" "MYTEST_ENV"
CEOF
run OUT bash -c "cd '$P12' && ./app.sh greet"
assert_contains "$OUT" "env=[dev]" "无环境变量用默认值"
run OUT bash -c "cd '$P12' && MYTEST_ENV=prod ./app.sh greet"
assert_contains "$OUT" "env=[prod]" "环境变量生效"
run OUT bash -c "cd '$P12' && MYTEST_ENV=prod ./app.sh greet -e cli"
assert_contains "$OUT" "env=[cli]" "命令行优先于环境变量"

begin "位置参数校验"
P13=$(fixture t13)
cat > "$P13/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "args=[$*]"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_expect_args "greet" 1 2
CEOF
run OUT bash -c "cd '$P13' && ./app.sh greet"
assert_rc 2 "$RUN_RC" "参数过少 rc2"
run OUT bash -c "cd '$P13' && ./app.sh greet a b c"
assert_rc 2 "$RUN_RC" "参数过多 rc2"
run OUT bash -c "cd '$P13' && ./app.sh greet a b"
assert_rc 0 "$RUN_RC" "范围内 rc0"

begin "互斥 flag"
P14=$(fixture t14)
cat > "$P14/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "ok"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_flag "greet" "json" "" "false" "json" "bool" "false"
cli_register_flag "greet" "yaml" "" "false" "yaml" "bool" "false"
cli_mutually_exclusive "greet" "out" json yaml
CEOF
run OUT bash -c "cd '$P14' && ./app.sh greet --json --yaml"
assert_rc 2 "$RUN_RC" "互斥冲突 rc2"
run OUT bash -c "cd '$P14' && ./app.sh greet --json"
assert_rc 0 "$RUN_RC" "单个使用 rc0"

begin "帮助分组"
P15=$(fixture t15)
cat > "$P15/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo ok; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_command "deploy" "cli_greet_func" "部署" "" "app.sh deploy"
cli_set_group "greet" "日常"
cli_set_group "deploy" "运维"
CEOF
run OUT bash -c "cd '$P15' && ./app.sh --help"
H="$(echo "$OUT" | strip_ansi)"
assert_contains "$H" "日常" "帮助显示分组标题 日常"
assert_contains "$H" "运维" "帮助显示分组标题 运维"


# ============ 27. v1.4.0：flag 类型 ============
begin "flag 类型 int/duration/count/slice"
P20=$(fixture t20)
( cd "$P20" && ./bash-cli.sh add build --main-script app.sh >/dev/null 2>&1 )
cat > "$P20/commands/build.sh" <<'CEOF'
#!/usr/bin/env bash
cli_build_func() {
  echo "n=[$(cli_get_flag n)] d=[$(cli_get_flag d)] v=[$(cli_get_flag v)] s=[$(cli_get_flag s)]"
}
cli_register_command "build" "cli_build_func" "构建" "" "app.sh build"
cli_register_flag "build" "n" "" "3"  "次数" "int" "false"
cli_register_flag "build" "d" "" "30s" "超时" "duration" "false"
cli_register_flag "build" "v" "" "0"  "级别" "count" "false"
cli_register_flag "build" "s" "" ""   "标签" "slice" "false"
CEOF
run OUT bash -c "cd '$P20' && ./app.sh build --n 9"
assert_contains "$OUT" "n=[9]" "int 正常"
run OUT bash -c "cd '$P20' && ./app.sh build --n abc"
assert_rc 2 "$RUN_RC" "int 非法 rc2"
run OUT bash -c "cd '$P20' && ./app.sh build --d 1h30m"
assert_contains "$OUT" "d=[1h30m]" "duration 正常"
run OUT bash -c "cd '$P20' && ./app.sh build --d xyz"
assert_rc 2 "$RUN_RC" "duration 非法 rc2"
run OUT bash -c "cd '$P20' && ./app.sh build --v --v --v"
assert_contains "$OUT" "v=[3]" "count 累加"
run OUT bash -c "cd '$P20' && ./app.sh build --s a,b"
assert_contains "$OUT" "s=[a,b]" "slice 逗号"
run OUT bash -c "cd '$P20' && ./app.sh build --s a --s b"
assert_contains "$OUT" "s=[a,b]" "slice 重复累加"

begin "持久 flag 继承到子命令"
P21=$(fixture t21)
( cd "$P21" && ./bash-cli.sh add deploy --main-script app.sh >/dev/null 2>&1 )
cat > "$P21/commands/deploy.sh" <<'CEOF'
#!/usr/bin/env bash
cli_deploy_func() { echo "jobs=[$(cli_get_flag jobs)]"; }
cli_register_command "deploy" "cli_deploy_func" "部署" "" "app.sh deploy"
cli_register_persistent_flag "root" "jobs" "j" "1" "并行数" "int" "false"
CEOF
run OUT bash -c "cd '$P21' && ./app.sh deploy -j 8"
assert_contains "$OUT" "jobs=[8]" "子命令使用父级持久 flag"
run OUT bash -c "cd '$P21' && ./app.sh deploy"
assert_contains "$OUT" "jobs=[1]" "子命令得到持久 flag 默认值"

begin "Hooks pre/post 顺序与返回码"
P22=$(fixture t22)
( cd "$P22" && ./bash-cli.sh add deploy --main-script app.sh >/dev/null 2>&1 )
cat > "$P22/commands/deploy.sh" <<'CEOF'
#!/usr/bin/env bash
pre_root()  { echo "PRE_ROOT"; }
pre_dep()   { echo "PRE_DEP"; }
post_dep()  { echo "POST_DEP"; }
post_root() { echo "POST_ROOT"; }
cli_deploy_func() { echo "RUN"; return 7; }
cli_register_command "deploy" "cli_deploy_func" "部署" "" "app.sh deploy"
cli_set_hook "root" pre pre_root
cli_set_hook "deploy" pre pre_dep
cli_set_hook "deploy" post post_dep
cli_set_hook "root" post post_root
CEOF
run OUT bash -c "cd '$P22' && ./app.sh deploy"
assert_contains "$OUT" "PRE_ROOT" "pre root 执行"
assert_contains "$OUT" "PRE_DEP" "pre cmd 执行"
assert_contains "$OUT" "POST_DEP" "post cmd 执行"
assert_contains "$OUT" "POST_ROOT" "post root 执行"
assert_eq "PRE_ROOT" "$(echo "$OUT" | grep -m1 PRE_)" "pre 从 root 开始"
assert_eq 7 "$RUN_RC" "命令返回码透传"

begin "bash 补全"
P23=$(fixture t23)
( cd "$P23" && ./bash-cli.sh add deploy --main-script app.sh >/dev/null 2>&1 && ./bash-cli.sh add build --main-script app.sh >/dev/null 2>&1 )
cat > "$P23/commands/deploy.sh" <<'CEOF'
#!/usr/bin/env bash
cli_deploy_func() { echo ok; }
cli_register_command "deploy" "cli_deploy_func" "部署" "" "app.sh deploy"
cli_register_command "build" "cli_deploy_func" "构建" "" "app.sh build"
CEOF
run OUT bash -c "cd '$P23' && ./app.sh --generate-completion"
assert_contains "$OUT" "complete -o nosort" "生成补全脚本"
assert_contains "$OUT" "__complete" "补全脚本调用 __complete"
run OUT bash -c "cd '$P23' && ./app.sh __complete ''"
assert_contains "$OUT" "deploy" "__complete 列出子命令"
run OUT bash -c "cd '$P23' && ./app.sh __complete d"
assert_contains "$OUT" "deploy" "前缀过滤子命令"
assert_not_contains "$OUT" "build" "前缀过滤生效"
run OUT bash -c "cd '$P23' && ./app.sh --help"
assert_not_contains "$OUT" "__complete" "内部补全命令不出现在帮助"


# ============ 30. 符号链接安装（CLI_HOME）============
begin "符号链接安装"
P30=$(fixture t30)
run OUT bash -c "cd '$P30' && ./bash-cli.sh add deploy --main-script app.sh"
mkdir -p "$WORK/linkbin"
ln -sf "$P30/app.sh" "$WORK/linkbin/app"
run OUT bash -c "cd /tmp && '$WORK/linkbin/app' greet --name bob"
assert_rc 0 "$RUN_RC" "通过符号链接运行 rc0"
assert_contains "$OUT" "name=[bob]" "符号链接下命令正常执行"
run OUT bash -c "cd '$P30' && ./bash-cli.sh bundle app.sh"
assert_contains "$OUT" "Success" "bundle 在 CLI_HOME 模板下成功"
assert_eq "true" "$([ -f "$P30/app-bundled.sh" ] && echo true || echo false)" "打包产物存在"

# ============ 31. 帮助分组顺序 ============
begin "帮助分组顺序"
P31=$(fixture t31)
cat > "$P31/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo ok; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_command "user"  "cli_greet_func" "用户"   "" "app.sh user"
cli_set_group "greet" "乙组"
cli_set_group "user"  "甲组"
cli_set_group_order "甲组" "乙组"
CEOF
run OUT bash -c "cd '$P31' && ./app.sh --help"
H="$(echo "$OUT" | strip_ansi)"
FIRST=$(echo "$H" | grep -n "甲组" | head -1 | cut -d: -f1)
SECOND=$(echo "$H" | grep -n "乙组" | head -1 | cut -d: -f1)
assert_eq "true" "$([ -n "$FIRST" ] && [ -n "$SECOND" ] && [ "$FIRST" -lt "$SECOND" ] && echo true || echo false)" "分组按声明顺序显示"


# ============ 32. 补全的可发现性 ============
begin "补全功能可发现"
P32=$(fixture t32)
run OUT bash -c "cd '$P32' && ./app.sh --help"
H="$(echo "$OUT" | strip_ansi)"
assert_contains "$H" "completion" "根帮助列出 completion 命令"
assert_contains "$H" "bash completion" "根帮助有补全提示行"
assert_contains "$H" "app.sh completion bash" "提示里给出具体用法"
run OUT bash -c "cd '$P32' && ./app.sh completion --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "生成 shell 补全脚本" "completion --help 有说明"
run OUT bash -c "cd '$P32' && ./app.sh completion bash"
assert_contains "$OUT" "complete -o nosort" "completion bash 输出脚本"
run OUT bash -c "cd '$P32' && ./app.sh completion zsh"
assert_rc 2 "$RUN_RC" "不支持的 shell rc2"
run OUT bash -c "cd '$P32' && ./app.sh completion"
assert_contains "$OUT" "complete -o nosort" "无参数默认 bash"

begin "空项目：内置命令不算有命令"
P33=$(fixture t33)
rm -f "$P33"/commands/*.sh
# 去掉 source 行（纯 bash 重写，避免 BSD sed -i 不兼容）
_tmp_ps="$P33/app.sh.tmp"
while IFS= read -r _l; do
    case "$_l" in
        *'commands/'*) continue ;;
    esac
    printf '%s\n' "$_l" >> "$_tmp_ps"
done < "$P33/app.sh"
mv "$_tmp_ps" "$P33/app.sh"
chmod +x "$P33/app.sh"
run OUT bash -c "cd '$P33' && ./app.sh --help"
H="$(echo "$OUT" | strip_ansi)"
assert_contains "$H" "no commands yet" "空项目仍提示如何添加命令"
assert_contains "$H" "completion" "空项目也列出内置 completion"


# ============ 33. 语言惰性切换 ============
begin "CLI_LANG 在 source 之后设置也生效"
P34=$(fixture t34)
cat > "$P34/app2.sh" <<'CEOF'
#!/usr/bin/env bash
source "$(dirname "$0")/bash-cli.sh"
CLI_LANG=zh
cli_register_global_flag "help" "h" "false" "help" "bool" "false"
source "$(dirname "$0")/commands/greet.sh"
cli_run "$@"
CEOF
chmod +x "$P34/app2.sh"
run OUT bash -c "cd '$P34' && ./app2.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "可用命令" "CLI_LANG=zh 在 source 后生效"
run OUT bash -c "cd '$P34' && env -u CLI_LANG -u LC_ALL LANG=zh_CN.UTF-8 ./app.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "可用命令" "LANG=zh_CN 自动中文（LC_ALL 未设时）"
run OUT bash -c "cd '$P34' && env -u CLI_LANG LC_ALL=zh_CN.UTF-8 ./app.sh --help"
assert_contains "$(echo "$OUT" | strip_ansi)" "可用命令" "LC_ALL=zh_CN 优先级更高"


# ============ 34. v1.4.3：env 值校验 + 绑定继承 ============
begin "环境变量绑定的类型校验"
P35=$(fixture t35)
cat > "$P35/commands/greet.sh" <<'CEOF'
#!/usr/bin/env bash
cli_greet_func() { echo "n=[$(cli_get_flag n)]"; }
cli_register_command "greet" "cli_greet_func" "打招呼" "" "app.sh greet"
cli_register_flag "greet" "n" "" "1" "次数" "int" "false"
cli_bind_env "greet" "n" "TEST_INT"
cli_register_persistent_flag "root" "timeout" "" "20" "超时" "int" "false"
cli_bind_env "root" "timeout" "TEST_TIMEOUT"
cli_register_command "deploy" "cli_greet_func" "部署" "" "app.sh deploy"
CEOF
run OUT bash -c "cd '$P35' && TEST_INT=5 ./app.sh greet"
assert_contains "$OUT" "n=[5]" "env 合法值生效"
run OUT bash -c "cd '$P35' && TEST_INT=abc ./app.sh greet"
assert_rc 2 "$RUN_RC" "env 非法值 rc2"
assert_contains "$OUT" "expects an integer" "env 非法值给出类型错误"
assert_contains "$OUT" "环境变量 TEST_INT" "错误里指明来源变量"

begin "env 绑定随持久 flag 继承"
run OUT bash -c "cd '$P35' && TEST_TIMEOUT=77 ./app.sh deploy"
assert_rc 0 "$RUN_RC" "子命令继承的持久 flag 接受合法 env 值"
run OUT bash -c "cd '$P35' && TEST_TIMEOUT=xx ./app.sh deploy"
assert_rc 2 "$RUN_RC" "子命令继承的 env 非法值 rc2"

# ============ 汇总 ============
TOTAL=$((PASS + FAIL))
echo
echo "────────────────────────────────────"
if (( FAIL == 0 )); then
    printf '  \033[32m全部通过\033[0m · %d 项断言\n' "$TOTAL"
    exit 0
else
    printf '  \033[31m失败 %d / %d\033[0m\n' "$FAIL" "$TOTAL"
    echo "  失败明细:"
    for c in "${FAILED_CASES[@]}"; do echo "    - $c"; done
    exit 1
fi
