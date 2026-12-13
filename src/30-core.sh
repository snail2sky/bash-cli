cli_register_command() {
    local cmd_path="$1"
    local func_name="$2"
    local short_desc="$3"
    local long_desc="${4:-}"
    local example="${5:-}"

    if [[ -z "$cmd_path" ]]; then
        cmd_path="root" # Special internal path for the root command
    fi

    if [[ -z "$func_name" || -z "$short_desc" ]]; then
        echo -e "${CLI_COLOR_RED}Error: cli_register_command requires at least command path, function name, and short description.${CLI_COLOR_RESET}" >&2
        return 1
    fi

    CLI_COMMANDS["$cmd_path"]="$func_name"
    CLI_COMMAND_DESCRIPTIONS["$cmd_path"]="$short_desc"
    CLI_COMMAND_LONG_DESCRIPTIONS["$cmd_path"]="$long_desc"
    CLI_COMMAND_EXAMPLES["$cmd_path"]="$example"
}

# Function to register a flag for a specific command or globally.
# Args: <user_command_path> <flag_name> <short_char> <default_value> <description> <type> [required]
cli_register_flag() {
    local cmd_path="$1"
    local flag_name="$2"
    local short_char="$3"
    local default_value="$4"
    local description="$5"
    local type="$6"
    local required="${7:-false}" # Default to false if not provided

    if [[ -z "$cmd_path" ]]; then
        cmd_path="root" # Special internal path for global flags
    fi

    if [[ -z "$flag_name" || -z "$description" || -z "$type" ]]; then
        echo -e "${CLI_COLOR_RED}Error: cli_register_flag requires at least command path, flag name, description, and type.${CLI_COLOR_RESET}" >&2
        return 1
    fi

    local key="${cmd_path}_${flag_name}"
    CLI_FLAGS["$key"]="$flag_name"
    CLI_FLAG_DESCRIPTIONS["$key"]="$description"
    CLI_FLAG_SHORT_CHARS["$key"]="$short_char"
    CLI_FLAG_DEFAULT_VALUES["$key"]="$default_value"
    CLI_FLAG_TYPES["$key"]="$type"
    CLI_FLAG_REQUIRED["$key"]="$required"
}

# Convenience wrapper for cli_register_flag to register global flags.
# Args: <flag_name> <short_char> <default_value> <description> <type> [required]
cli_register_global_flag() {
    cli_register_flag "root" "$@"
}

# Retrieve the parsed value of a flag for the current command context.
# Args: <flag_name>
# Returns: The flag's value or an empty string if not found/set.
cli_get_flag() {
    local flag_name="$1"
    local value="${CLI_PARSED_FLAGS["${CLI_CURRENT_COMMAND}_${flag_name}"]}"

    # Fallback to global flag if not found in current command context
    if [[ -z "$value" ]]; then
        value="${CLI_PARSED_FLAGS["root_${flag_name}"]}"
    fi
    echo "$value"
}

# Retrieve the parsed value of a specific global flag.
# Args: <flag_name>
# Returns: The global flag's value or an empty string if not found/set.
cli_get_global_flag() {
    local flag_name="$1"
    echo "${CLI_PARSED_FLAGS["root_${flag_name}"]}"
}

# Displays the help message for a given command.
# Args: [command_path]
# 按终端宽度折行输出（缩进两格）；COLUMNS 未知时默认 100

# ──────────────────────────────────────────────────────────────
# 扩展 API（对标 cobra 的常用能力）
# ──────────────────────────────────────────────────────────────
declare -A _CLI_EXPLICIT=()    # 命令行显式设置的 flag（用于 env 绑定优先级）
declare -A _CLI_ALIASES=()       # 别名 → 真实命令路径
declare -A _CLI_HIDDEN_CMD=()    # 命令路径 → 1（不出现在帮助列表）
declare -A _CLI_HIDDEN_FLAG=()   # cmd_flag → 1（不出现在帮助）
declare -A _CLI_ENV_BIND=()      # cmd_flag → 环境变量名
declare -A _CLI_ARG_SPEC=()      # 命令 → "min:max"（max 为 - 表示不限）
declare -A _CLI_FLAG_GROUP=()    # 命令 → "组名:flag1,flag2"

# 命令别名：cli <别名> 等价于 cli <真实路径>
# 用法: cli_register_alias <alias> <target-command-path>
cli_register_alias() {
    _CLI_ALIASES["$1"]="$2"
}

# 隐藏命令（不出现在帮助中，但仍可执行）
cli_hide_command() { _CLI_HIDDEN_CMD["$1"]=1; }

# 隐藏某个命令的 flag（帮助里不显示）
cli_hide_flag() { _CLI_HIDDEN_FLAG["$1_$2"]=1; }

# flag 环境变量绑定：flag 未显式给出时读取环境变量
# 用法: cli_bind_env <cmd_path> <flag_name> <ENV_VAR>
cli_bind_env() { _CLI_ENV_BIND["$1_$2"]="$3"; }

# 位置参数数量校验
# 用法: cli_expect_args <cmd_path> <min> <max|->   （- 表示不限）
cli_expect_args() { _CLI_ARG_SPEC["$1"]="$2:$3"; }

# 互斥 flag 组：同一组内最多出现一个
# 用法: cli_mutually_exclusive <cmd_path> <group> <flag1> <flag2> [...]
cli_mutually_exclusive() {
    local cmd="$1" group="$2"; shift 2
    _CLI_FLAG_GROUP["${cmd}_${group}"]="$*"
}

# 帮助分组：给命令归类（root 帮助里分组展示）
declare -A _CLI_CMD_GROUP=()
declare -a _CLI_GROUP_ORDER=()
cli_set_group() { _CLI_CMD_GROUP["$1"]="$2"; }
# 显式指定帮助分组的显示顺序
cli_set_group_order() { _CLI_GROUP_ORDER=("$@"); }

# 解析别名 → 真实命令路径
_cli_resolve_alias() {
    local p="$1"
    [[ -v _CLI_ALIASES["$p"] ]] && echo "${_CLI_ALIASES["$p"]}" || echo "$p"
}

# ── v1.4.0：持久 flag / Hooks / 补全 ─────────────────────────
declare -A _CLI_INHERIT_FLAGS=()   # cmd → 空格分隔的 flag 名（继承给所有子孙命令）
declare -A _CLI_HOOK_PRE=()        # cmd → 函数名（执行前）
declare -A _CLI_HOOK_POST=()       # cmd → 函数名（执行后）

# 注册“持久 flag”：在 cmd 上注册，并自动继承给其所有子孙命令
# 用法: cli_register_persistent_flag <cmd> <name> <short> <default> <desc> <type> <required>
cli_register_persistent_flag() {
    local cmd="$1"; shift
    cli_register_flag "$cmd" "$@"
    local fname="$1"
    _CLI_INHERIT_FLAGS["$cmd"]="${_CLI_INHERIT_FLAGS["$cmd"]:-} ${fname}"
}

# 注册 Hook：<cmd> <pre|post> <function>
cli_set_hook() {
    case "$2" in
        pre)  _CLI_HOOK_PRE["$1"]="$3" ;;
        post) _CLI_HOOK_POST["$1"]="$3" ;;
        *) echo "cli_set_hook: 第二个参数必须是 pre 或 post" >&2; return 1 ;;
    esac
}

# 把祖先命令的持久 flag 物化到当前命令（在解析出命令路径后调用）
_cli_apply_inherited_flags() {
    local cmd="$1" anc key f
    # 收集祖先链（root → 父 → ... → cmd）
    local -a chain=()
    local cur="$cmd"
    while [[ "$cur" != "root" && -n "$cur" ]]; do
        chain=("$cur" "${chain[@]}")
        [[ "$cur" == *.* ]] && cur="${cur%.*}" || cur="root"
    done
    chain=("root" "${chain[@]}")
    for anc in "${chain[@]}"; do
        [[ -n "${_CLI_INHERIT_FLAGS["$anc"]:-}" ]] || continue
        for f in ${_CLI_INHERIT_FLAGS["$anc"]}; do
            [[ -v CLI_FLAGS["${cmd}_${f}"] ]] && continue   # 已单独注册则跳过
            [[ -v CLI_FLAGS["${anc}_${f}"] ]] || continue
            local src="${anc}_${f}" dst="${cmd}_${f}"
            CLI_FLAGS["$dst"]="${CLI_FLAGS["$src"]}"
            CLI_FLAG_DESCRIPTIONS["$dst"]="${CLI_FLAG_DESCRIPTIONS["$src"]}"
            CLI_FLAG_SHORT_CHARS["$dst"]="${CLI_FLAG_SHORT_CHARS["$src"]}"
            CLI_FLAG_TYPES["$dst"]="${CLI_FLAG_TYPES["$src"]}"
            CLI_FLAG_DEFAULT_VALUES["$dst"]="${CLI_FLAG_DEFAULT_VALUES["$src"]}"
            CLI_FLAG_REQUIRED["$dst"]="${CLI_FLAG_REQUIRED["$src"]}"
            # 环境变量绑定也要跟着继承，否则 FOO=abc 这类校验对子命令失效
            [[ -v _CLI_ENV_BIND["$src"] ]] && _CLI_ENV_BIND["$dst"]="${_CLI_ENV_BIND["$src"]}"
        done
    done
    _cli_build_flag_index
}

# 执行 Hook 链：pre 从 root 往下，post 从 cmd 往上
_cli_run_hooks() {
    local phase="$1" cmd="$2"
    local -a chain=()
    local cur="$cmd"
    while [[ "$cur" != "root" && -n "$cur" ]]; do
        chain=("$cur" "${chain[@]}")
        [[ "$cur" == *.* ]] && cur="${cur%.*}" || cur="root"
    done
    chain=("root" "${chain[@]}")
    if [[ "$phase" == "pre" ]]; then
        for c in "${chain[@]}"; do
            local fn="${_CLI_HOOK_PRE["$c"]:-}"
            [[ -n "$fn" ]] && declare -F "$fn" >/dev/null && "$fn"
        done
    else
        local -a rev=()
        for c in "${chain[@]}"; do rev=("$c" "${rev[@]}"); done
        for c in "${rev[@]}"; do
            local fn="${_CLI_HOOK_POST["$c"]:-}"
            [[ -n "$fn" ]] && declare -F "$fn" >/dev/null && "$fn"
        done
    fi
}

# flag 值类型校验：成功返回 0
_cli_validate_flag_value() {
    local type="$1" name="$2" val="$3"
    case "$type" in
        string|bool) return 0 ;;
        int)
            [[ "$val" =~ ^-?[0-9]+$ ]] && return 0
            echo -e "${CLI_COLOR_RED}Error: flag --${name} expects an integer, got '${val}'.${CLI_COLOR_RESET}" >&2
            return 1 ;;
        duration)
            [[ "$val" =~ ^([0-9]+(\.[0-9]+)?(ns|us|µs|ms|s|m|h))+$ ]] && return 0
            echo -e "${CLI_COLOR_RED}Error: flag --${name} expects a duration (e.g. 30s, 5m, 1h30m), got '${val}'.${CLI_COLOR_RESET}" >&2
            return 1 ;;
        count|slice) return 0 ;;
        *)
            echo -e "${CLI_COLOR_RED}Error: unknown flag type '${type}' for --${name}.${CLI_COLOR_RESET}" >&2
            return 1 ;;
    esac
}

# ── 框架内置：补全支持（在任何项目里都可用）───────────────
# 隐藏命令 __complete：供 bash 补全脚本调用
cli_register_command "__complete" "cli__complete_func" "internal completion" "" ""
cli_hide_command "__complete"

# 可见命令 completion：生成 bash 补全脚本（cobra 的 completion 子命令）
cli_register_command "completion" "cli_completion_func" \
    "生成 shell 补全脚本" \
    "输出 bash 补全脚本；装到补全目录后即可 Tab 补全命令与 flag。用法: <cli> completion [bash]" \
    "<cli> completion bash > /etc/bash_completion.d/$(basename "$0" .sh)"
cli_register_flag "completion" "shell" "" "bash" "目标 shell（bash）" "string" "false"
cli_expect_args "completion" 0 1
# 框架内置命令（不参与"空项目"判定）
declare -A _CLI_BUILTIN_CMD=([completion]=1 [__complete]=1)
# 隐藏全局 flag：输出 bash 补全脚本
cli_register_global_flag "generate-completion" "" "false" "Print bash completion script and exit." "bool" "false"
cli_hide_flag "root" "generate-completion"

# completion 命令：输出补全脚本
cli_completion_func() {
    local shell="${1:-$(cli_get_flag shell)}"
    [[ "$shell" == "bash" || -z "$shell" ]] || {
        echo "Error: 目前只支持 bash（收到: $shell）" >&2
        return "$CLI_EX_USAGE"
    }
    _cli_emit_completion
}
