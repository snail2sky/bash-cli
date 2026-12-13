#!/usr/bin/env bash
# bash-cli.sh — 版本由 build.sh 从仓库根 VERSION 文件注入（勿手改下一行）
CLI_BASH_CLI_VERSION="1.4.3"
# A robust, modular, and easy-to-use Bash Command Line Interface (CLI) framework (Bash 4.x+ required).

if [[ -z "${BASH_VERSINFO[0]:-}" || "${BASH_VERSINFO[0]}" -lt 4 ]]; then
    echo "Error: This bundler requires Bash 4.x or higher." >&2
    exit 1
fi
# --- Global Configuration and Variables ---
declare -A _BUNDLER_PROCESSED_FILES # Tracks files already processed to avoid infinite loops and duplication.
_BUNDLER_CONTENT_QUEUE=()            # Stores file paths in the order they should be included.
_BUNDLER_CLI_RUN_LINE=""             # Stores the cli_run "$@" line from the main script.


declare -A CLI_COMMANDS       # Stores command metadata: [command_path]=function_name
declare -A CLI_COMMAND_DESCRIPTIONS # Stores command short descriptions: [command_path]=description
declare -A CLI_COMMAND_LONG_DESCRIPTIONS # Stores command long descriptions: [command_path]=long_description
declare -A CLI_COMMAND_EXAMPLES # Stores command examples: [command_path]=example
declare -A _CLI_FLAG_INDEX=()  # 索引: flag名 → 空格分隔注册键（O(1) 查找优化）
declare -A _CLI_SHORT_INDEX=() # 索引: 短字符 → 空格分隔注册键
declare -A CLI_FLAGS          # Stores flag metadata: [command_path_flag_name]=value
declare -A CLI_FLAG_DESCRIPTIONS # Stores flag descriptions: [command_path_flag_name]=description
declare -A CLI_FLAG_SHORT_CHARS # Stores short flag chars: [command_path_flag_name]=short_char
declare -A CLI_FLAG_TYPES     # Stores flag types: [command_path_flag_name]=type (string/bool)
declare -A CLI_FLAG_DEFAULT_VALUES # Stores flag default values: [command_path_flag_name]=default_value
declare -A CLI_FLAG_REQUIRED  # Stores if flag is required: [command_path_flag_name]=true/false

declare -A CLI_PARSED_FLAGS   # Stores parsed flag values during runtime: [flag_name]=value
CLI_POSITIONAL_ARGS=()        # Stores positional arguments during runtime
CLI_CURRENT_COMMAND=""        # Tracks the currently executing command path
CLI_TOOL_NAME="$(basename "$0")" # The name of the main CLI script
# 生成的项目可在自己的主脚本里设置 CLI_TOOL_VERSION（缺省空）
CLI_TOOL_VERSION="${CLI_TOOL_VERSION:-}"

# 打印版本：<tool> <tool_version> (bash-cli <framework_version>)
_cli_print_version() {
    if [[ -n "$CLI_TOOL_VERSION" ]]; then
        printf '%s %s (bash-cli %s)\n' "$CLI_TOOL_NAME" "$CLI_TOOL_VERSION" "$CLI_BASH_CLI_VERSION"
    else
        printf '%s %s\n' "$CLI_TOOL_NAME" "$CLI_BASH_CLI_VERSION"
    fi
}


# ANSI escape codes for coloring output
CLI_COLOR_RESET=$'\033[0m'

CLI_COLOR_RED=$'\033[0;31m'
CLI_COLOR_GREEN=$'\033[0;32m'
CLI_COLOR_YELLOW=$'\033[0;33m'
# shellcheck disable=SC2034  # 调色板: 供使用者自定义输出着色
CLI_COLOR_BLUE=$'\033[0;34m'
CLI_COLOR_CYAN=$'\033[0;36m'
CLI_COLOR_BOLD=$'\033[1m'
# 遵循 https://no-color.org ：设置了 NO_COLOR（非空）或 CLI_PLAIN=1 时禁用颜色
if [[ -n "${NO_COLOR:-}" || "${CLI_PLAIN:-0}" == "1" ]]; then
    CLI_COLOR_RESET=''; CLI_COLOR_RED=''; CLI_COLOR_GREEN=''
    CLI_COLOR_YELLOW=''; CLI_COLOR_BLUE=''; CLI_COLOR_CYAN=''
    CLI_COLOR_BOLD=''
fi


# Logging functions
_bundler_log_error() { echo -e "${CLI_COLOR_RED}Error: $*${CLI_COLOR_RESET}" >&2; }
_bundler_log_success() { echo -e "${CLI_COLOR_GREEN}Success: $*${CLI_COLOR_RESET}"; }
_bundler_log_info() { echo -e "${CLI_COLOR_CYAN}Info: $*${CLI_COLOR_RESET}"; }
_bundler_log_warn() { echo -e "${CLI_COLOR_YELLOW}Warning: $*${CLI_COLOR_RESET}" >&2; }

# --- Utility Function: Get absolute path of a file ---
# This version is designed to be more robust by trying multiple resolution methods
# and explicitly checking file existence.
# Args: <path> <base_directory_for_resolution> (base_directory should be absolute)
# Output: Absolute path if file exists, otherwise empty string.

# ── 可观测性 ──────────────────────────────────────────────
# CLI_LOG_LEVEL: 0=quiet 1=normal(默认) 2=verbose 3=trace
CLI_LOG_LEVEL="${CLI_LOG_LEVEL:-1}"

_cli_log() { # <级别> <消息...>  输出到 stderr
    local lvl="$1"; shift
    (( ${CLI_LOG_LEVEL:-1} >= lvl )) || return 0
    printf '%s\n' "$*" >&2
}

# ── i18n（内置中英词表；CLI_LANG 或 LANG 决定，缺省中文）──
declare -A _CLI_I18N=()
_cli_i18n_init() {
    # 语言判定：CLI_LANG 优先；C/POSIX/空 → 英文（国际化默认）；zh* → 中文
    local lang="${CLI_LANG:-${LC_ALL:-${LANG:-}}}"
    lang="${lang%%.*}"
    case "$lang" in zh*) _CLI_I18N_LANG="zh" ;; *) _CLI_I18N_LANG="en" ;; esac
    case "$lang" in
        zh*) _CLI_I18N=([usage]="用法:" [description]="描述:" \
                       [available_commands]="可用命令:" [flags]="参数:" \
                       [command_options]="命令专属选项:" [no_flags]="  该命令无参数。" \
                       [required]="(必填)" [examples]="示例:" [orphan_hint]="父命令缺失" [no_commands_hint]="（暂无命令：用 bash-cli.sh add <name> --main-script <cli> 添加）" \
                         [completion_hint]="bash 补全：运行 <cli> completion bash 生成，或查看 <cli> completion --help" \
                         [other_commands]="其他") ;;
        *)   _CLI_I18N=([usage]="USAGE:" [description]="DESCRIPTION:" \
                       [available_commands]="AVAILABLE COMMANDS:" [flags]="FLAGS:" \
                       [command_options]="COMMAND SPECIFIC OPTIONS:" [no_flags]="  No flags available for this command." \
                       [required]="(required)" [examples]="EXAMPLES:" [orphan_hint]="parent command missing" [no_commands_hint]="(no commands yet: add one with 'bash-cli.sh add <name> --main-script <cli>')" \
                         [completion_hint]="bash completion: run '<cli> completion bash' to generate, or '<cli> completion --help'" \
                         [other_commands]="OTHER") ;;
    esac
}
_cli_t() {
    local k="$1"
    # 语言可能在 source 之后才被设置（如 CLI_LANG=zh），变化时重新初始化
    local _cur_lang="${CLI_LANG:-${LC_ALL:-${LANG:-}}}"
    _cur_lang="${_cur_lang%%.*}"
    case "$_cur_lang" in zh*) _cur_lang="zh" ;; *) _cur_lang="en" ;; esac
    if [[ "${_CLI_I18N_LANG:-}" != "$_cur_lang" ]]; then
        _cli_i18n_init
    fi
    printf '%s' "${_CLI_I18N[$k]:-$1}"
}
_cli_i18n_init

# ── 弃用机制 ──────────────────────────────────────────────
declare -A _CLI_DEPRECATIONS=()
cli_deprecate() { # <command> <message>
    _CLI_DEPRECATIONS["$1"]="$2"
}
_cli_check_deprecation() { # <command>
    local msg="${_CLI_DEPRECATIONS[$1]:-}"
    [[ -n "$msg" ]] && _cli_log 1 "$(printf '\033[33m[deprecated]\033[0m %s: %s' "$1" "$msg")"
    return 0
}
# 纯 bash 相对路径：_cli_relpath <base_dir> <target_abs> → 输出相对路径
# 跨平台（BSD/GNU 通吃），不依赖 realpath --relative-to
_cli_relpath() {
    local base="$1" target="$2"
    # 规范化：去尾部斜杠、去 . 段
    base="${base%/}"; target="${target%/}"
    local -a b_raw t_raw b_parts t_parts
    IFS='/' read -r -a b_raw <<< "${base#/}"
    IFS='/' read -r -a t_raw <<< "${target#/}"
    # 归一化：丢弃 "."，处理 ".."
    _cli_norm_parts() {
        local -a _np_out=() comp
        for comp in "$@"; do
            case "$comp" in
                ""|".") continue ;;
                "..") if (( ${#_np_out[@]} > 0 )); then unset '_np_out[-1]'; else _np_out+=(".."); fi ;;
                *) _np_out+=("$comp") ;;
            esac
        done
        printf '%s\n' "${_np_out[@]}"
    }
    local _b_norm _t_norm
    _b_norm="$(_cli_norm_parts "${b_raw[@]}")"
    _t_norm="$(_cli_norm_parts "${t_raw[@]}")"
    mapfile -t b_parts <<< "$_b_norm"
    mapfile -t t_parts <<< "$_t_norm"
    [[ -z "${b_parts[0]:-}" ]] && b_parts=()
    [[ -z "${t_parts[0]:-}" ]] && t_parts=()
    # 去掉公共前缀
    local i=0 max=${#b_parts[@]}
    (( ${#t_parts[@]} < max )) && max=${#t_parts[@]}
    while (( i < max )) && [[ "${b_parts[$i]}" == "${t_parts[$i]}" ]]; do i=$((i+1)); done
    local out="" j
    for (( j=i; j<${#b_parts[@]}; j++ )); do out+="../"; done
    for (( j=i; j<${#t_parts[@]}; j++ )); do out+="${t_parts[$j]}/"; done
    out="${out%/}"
    printf '%s' "${out:-.}"
}

_bundler_get_abs_path() {
    local target_path="$1"
    local base_dir="$2" # This should already be an absolute physical path

    local abs_path=""

    if [[ -z "$target_path" ]]; then
        echo ""
        return 1
    fi

    # Attempt 1: If target_path is already absolute
    if [[ "$target_path" = /* ]]; then
        abs_path="$target_path"
    else # Attempt 2: Resolve relative to base_dir
        # Avoid // in path, handle /path/./file and /path/../file
        abs_path="${base_dir}/${target_path}"
        # Canonicalize the path by temporarily changing directory in a subshell
        # This resolves `.` and `..` and removes redundant slashes
        (
            cd -P "$base_dir" >/dev/null 2>&1 && \
            abs_path="$(pwd -P "$target_path" 2>/dev/null)"
        ) || abs_path="" # If cd or pwd fails, clear abs_path
    fi

    # Attempt 3: Final check for existence using simple concatenation if above failed
    if [[ -z "$abs_path" || ! -f "$abs_path" ]]; then
        # Fallback to direct concatenation if resolution methods fail, then check existence
        local simple_concat_path="${base_dir}/${target_path}"
        if [[ -f "$simple_concat_path" ]]; then
            abs_path="$simple_concat_path"
        else
            echo "" # Still not found
            return 1
        fi
    fi

    # Final verification: Check if the resolved path actually points to a regular file
    if [[ -f "$abs_path" ]]; then
        echo "$abs_path"
        return 0
    else
        echo ""
        return 1
    fi
}


# --- Core Bundler Functions ---

# Helper function to extract sourced file path safely from a line.
# This is the improved logic to replace problematic regex.
# Args: <line>
# Output: sourced file path or empty string if not found.
_bundler_get_sourced_path() {
    local line="$1"
    local trimmed_line
    trimmed_line="$(echo "$line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')" # Trim leading/trailing whitespace
    local path=""

    # Check for "source <path>" or ". <path>"
    # Using `case` for more robust and compatible pattern matching.
    # Prioritize 'source ' then '. '
    if [[ "$trimmed_line" == source\ * ]]; then
        path="${trimmed_line#source }"
    elif [[ "$trimmed_line" == .\ * ]]; then
        path="${trimmed_line#. }"
    else
        echo "" # Not a source line
        return 0
    fi

    # Remove quotes if present.
    # Use parameter expansion for simpler cases, sed for robustness with mixed quotes/embedded quotes.
    if [[ "$path" == \"*\" ]] || [[ "$path" == \'*\' ]]; then
        path="$(echo "$path" | sed -e "s/^['\"]//" -e "s/['\"]$//")"
    fi

    # Remove comments after path, if any.
    # Note: Bash comments are typically from '#' to end of line.
    if [[ "$path" == *"#"* ]]; then
        path="${path%%#*}" # Remove anything after #
    fi

    # Trim any remaining whitespace after quote removal or comment removal.
    path="$(echo "$path" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"

    echo "$path"
}

# Function to recursively extract file content and queue them for bundling.
# It processes dependencies before adding itself to the content queue (depth-first).
# Args: <file_path_to_process> <current_directory_for_resolution> <is_main_script>
_bundler_extract_and_queue_content() {
    local file_path_to_process="$1"
    local current_dir="$2"

    # Use our robust _bundler_get_abs_path instead of realpath directly
    local abs_file_path
    abs_file_path=$(_bundler_get_abs_path "$file_path_to_process" "$current_dir")
    if [[ -z "$abs_file_path" ]]; then # Check if _bundler_get_abs_path returned empty (file not found/invalid)
        _bundler_log_error "File not found or invalid during bundling: '$file_path_to_process' (resolved from '$current_dir'). Please check path, permissions, or file existence."
        return 1
    fi

    # Check if already processed to avoid infinite loops and redundant inclusion
    if [[ -v _BUNDLER_PROCESSED_FILES["$abs_file_path"] ]]; then
        # _bundler_log_info "Skipping already processed file: $abs_file_path"
        return 0 # Already processed
    fi

    # Mark as processed *before* recursively calling, to handle circular dependencies properly
    _BUNDLER_PROCESSED_FILES["$abs_file_path"]="true"
    _bundler_log_info "Processing and queuing dependencies for: $abs_file_path"

    # Important: Recursively process sourced files *first* (depth-first search)
    # This ensures that dependencies appear before the files that source them in the final bundle.
    local temp_sourced_files=() # Store sourced files in this specific file to process them.
    while IFS= read -r line || [[ -n "$line" ]]; do
        local sourced_file_raw
        sourced_file_raw=$(_bundler_get_sourced_path "$line")
        if [[ -n "$sourced_file_raw" ]]; then
            # Skip sourcing bash-cli.sh itself explicitly within other scripts,
            # as it will be included as the core framework at the very beginning.
            if [[ "$(basename "$sourced_file_raw")" == "bash-cli.sh" ]]; then
                 _bundler_log_warn "Skipping explicit source of 'bash-cli.sh' in '$abs_file_path': '$line'. It will be pre-pended."
                 continue
            fi
            temp_sourced_files+=("$sourced_file_raw")
        fi
    done < "$abs_file_path"

    # Now, process the collected sourced files recursively
    local source_resolution_dir
    source_resolution_dir="${abs_file_path%/*}"   # 纯 bash，免 fork
    [[ "$source_resolution_dir" == "$abs_file_path" ]] && source_resolution_dir="."
    for sourced_file in "${temp_sourced_files[@]}"; do
        local resolved_source_path=""
        # Handle $(dirname "$0") in source paths. This is a common pattern.
        # shellcheck disable=SC2016  # ${CLI_HOME} 在此为字面量模式，不展开
        if [[ "$sourced_file" == *'${CLI_HOME}'* ]]; then
            # 新模板：source "${CLI_HOME}/xxx" —— CLI_HOME 即当前文件所在目录
              # shellcheck disable=SC2016
              local _sf _home_pat='${CLI_HOME}'
            _sf="$(printf '%s' "$sourced_file" | tr -d "\"'")"
            _sf="${_sf//"$_home_pat"/$source_resolution_dir}"
            resolved_source_path=$(_bundler_get_abs_path "$_sf" "$source_resolution_dir")
        elif [[ "$sourced_file" == *"\$(dirname \"\$0\")"* ]]; then
            # Replace $(dirname "$0") with the absolute path of the *current file being processed*
            local temp_path_with_base="${sourced_file//\$(dirname \"\$0\")/$source_resolution_dir}"
            temp_path_with_base=$(echo "$temp_path_with_base" | sed 's/\/\//\//g') # Clean up potential double slashes
            resolved_source_path=$(_bundler_get_abs_path "$temp_path_with_base" "$source_resolution_dir") # Use our custom resolver
        else
            resolved_source_path=$(_bundler_get_abs_path "$sourced_file" "$source_resolution_dir") # Use our custom resolver
        fi

        if [[ -z "$resolved_source_path" ]]; then
            _bundler_log_error "Could not resolve source path '$sourced_file' from '$abs_file_path'. Skipping."
            continue
	fi

        # Recursively queue the sourced file. Pass its own directory for its relative sources.
        local _rsd="${resolved_source_path%/*}"; [[ "$_rsd" == "$resolved_source_path" ]] && _rsd="."
        if ! _bundler_extract_and_queue_content "$resolved_source_path" "$_rsd"; then
            _bundler_log_error "Failed to process sourced file '$resolved_source_path'. Aborting bundle."
            return 1
        fi
    done

    # After all dependencies are processed, add the current file to the queue.
    # This ensures a topological sort (dependencies come before dependents).
    _BUNDLER_CONTENT_QUEUE+=("$abs_file_path")
    # _bundler_log_info "Added to content queue: $abs_file_path"

    return 0
}

# --- Core CLI Framework Functions ---

# Function to register a new command.
# Args: <user_command_path> <function_name> <short_description> [long_description] [example]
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
_cli_wrap() {
    local text="$1"
    local indent="  "
    local width="${COLUMNS:-100}"
    (( width < 40 )) && width=40
    local max=$(( width - ${#indent} ))
    local line="" word wrapped=""
    for word in $text; do
        if (( ${#line} + ${#word} + 1 > max )); then
            wrapped+="${indent}${line}"$'\n'
            line="$word"
        else
            [[ -n "$line" ]] && line+=" "
            line+="$word"
        fi
    done
    [[ -n "$line" ]] && wrapped+="${indent}${line}"$'\n'
    printf '%s' "$wrapped"
}

cli_display_help() {
    local cmd_path="${1:-root}" # Default to root command help

    # If the requested path doesn't exist, fall back to root help
    if [[ ! -v CLI_COMMANDS["$cmd_path"] && "$cmd_path" != "root" ]]; then
        echo -e "${CLI_COLOR_YELLOW}Warning: Command '${cmd_path}' not found. Displaying root help instead.${CLI_COLOR_RESET}" >&2
        cmd_path="root"
    fi

    local func_name="${CLI_COMMANDS["$cmd_path"]}"
    local short_desc="${CLI_COMMAND_DESCRIPTIONS["$cmd_path"]}"
    local long_desc="${CLI_COMMAND_LONG_DESCRIPTIONS["$cmd_path"]}"
    local example="${CLI_COMMAND_EXAMPLES["$cmd_path"]}"

    echo -e "${CLI_COLOR_BOLD}$(_cli_t usage)${CLI_COLOR_RESET}"
    if [[ -n "$example" ]]; then
        echo "  ${example}"
    else
        # Construct dynamic usage string for commands, showing subcommand path if applicable
        local usage_cmd_path="${cmd_path//root/}" # Remove 'root' if it's the root command
        if [[ -n "$usage_cmd_path" ]]; then
             echo "  ${CLI_TOOL_NAME} ${usage_cmd_path} [command] [flags]"
        else
            echo "  ${CLI_TOOL_NAME} [command] [flags]"
        fi
    fi
    echo ""

    if [[ -n "$short_desc" && "$cmd_path" != "root" ]]; then
        echo -e "${CLI_COLOR_BOLD}$(_cli_t description)${CLI_COLOR_RESET}"
        _cli_wrap "$short_desc"
        if [[ -n "$long_desc" ]]; then
            _cli_wrap "$long_desc"
        fi
        echo ""
    elif [[ "$cmd_path" == "root" ]]; then
        echo -e "${CLI_COLOR_BOLD}$(_cli_t description)${CLI_COLOR_RESET}"
        _cli_wrap "A powerful, modular, and easy-to-use Bash CLI framework."
        echo ""
    fi

    # Available Commands
    local sub_commands=()
    for key in "${!CLI_COMMANDS[@]}"; do
        [[ -v _CLI_HIDDEN_CMD["$key"] ]] && continue   # 隐藏命令不进列表
        if [[ "$key" != "root" ]]; then # 'root' is not a sub-command to itself
            if [[ "$cmd_path" == "root" ]]; then
                # Find top-level commands (e.g., "user", not "user.add")
                # Commands with dots are considered sub-commands (e.g., "user.add")
                if [[ ! "$key" =~ \. ]]; then
                    sub_commands+=("$key")
                fi
            elif [[ "$key" == "$cmd_path."* ]]; then
                # Find direct sub-commands for the current command (e.g., for "user", find "user.add", not "user.add.sub")
                local relative_path="${key#"$cmd_path".}"
                if [[ ! "$relative_path" =~ \. ]]; then
                    sub_commands+=("$key")
                fi
            fi
        fi
    done

    # Sort sub-commands alphabetically
    if (( ${#sub_commands[@]} > 0 )); then
        mapfile -t sub_commands < <(printf '%s\n' "${sub_commands[@]}" | sort)
    fi

    if [[ ${#sub_commands[@]} -gt 0 ]]; then
        echo -e "${CLI_COLOR_BOLD}$(_cli_t available_commands)${CLI_COLOR_RESET}"
        # 分组归桶：同组命令连续输出，组只出现一次
        local -a _g_order=() _g_plain=()
        local -A _g_bucket=()
        local sub_cmd _g _disp
        for sub_cmd in "${sub_commands[@]}"; do
            [[ -v _CLI_HIDDEN_CMD["$sub_cmd"] ]] && continue
            _g="${_CLI_CMD_GROUP["$sub_cmd"]:-}"
            if [[ "$cmd_path" != "root" || -z "$_g" ]]; then
                _g_plain+=("$sub_cmd")
            else
                if [[ ! -v _g_bucket["$_g"] ]]; then
                    _g_order+=("$_g")
                    _g_bucket["$_g"]=""
                fi
                _g_bucket["$_g"]+="$sub_cmd"$'\n'
            fi
        done
        # 若声明了显式顺序，按其排序
        if (( ${#_CLI_GROUP_ORDER[@]} > 0 )); then
            local -a _g_sorted=() _g_rest=()
            local _want _found
            for _want in "${_CLI_GROUP_ORDER[@]}"; do
                _found=0
                for _g in "${_g_order[@]}"; do [[ "$_g" == "$_want" ]] && _found=1; done
                (( _found )) && _g_sorted+=("$_want")
            done
            for _g in "${_g_order[@]}"; do
                _found=0
                for _want in "${_CLI_GROUP_ORDER[@]}"; do [[ "$_g" == "$_want" ]] && _found=1; done
                (( _found )) || _g_rest+=("$_g")
            done
            _g_order=("${_g_sorted[@]}" "${_g_rest[@]}")
        fi
        # 真实（非内置）命令数：为 0 时给出"如何添加命令"的提示
        local _real_count=0 _rc_cmd
        for _rc_cmd in "${sub_commands[@]}"; do
            [[ -v _CLI_BUILTIN_CMD["$_rc_cmd"] ]] && continue
            (( _real_count++ ))
        done
        if (( _real_count == 0 )); then
            echo ""
            echo "  $(_cli_t no_commands_hint)"
        fi

        local _line
        for _g in "${_g_order[@]}"; do
            echo ""
            printf "  %s:\n" "$_g"
            while IFS= read -r _line; do
                [[ -z "$_line" ]] && continue
                printf "  %-20s %s\n" "$_line" "${CLI_COMMAND_DESCRIPTIONS["$_line"]}"
            done <<< "${_g_bucket["$_g"]}"
        done
        # 未分组命令放在分组之后（有分组时才加小标题）
        if (( ${#_g_plain[@]} > 0 )); then
            (( ${#_g_order[@]} > 0 )) && { echo ""; printf "  %s:\n" "$(_cli_t other_commands)"; }
            for _g in "${_g_plain[@]}"; do
                _disp="${_g#"$cmd_path".}"
                [[ "$cmd_path" == "root" ]] && _disp="$_g"
                printf "  %-20s %s\n" "$_disp" "${CLI_COMMAND_DESCRIPTIONS["$_g"]}"
            done
        fi
        echo ""
    fi

    # 兜底：完全没有子命令时也给出提示（避免"看起来没有命令"的误解）
    if [[ "$cmd_path" == "root" && ${#sub_commands[@]} -eq 0 ]]; then
        local _any_orphan=false _o
        for _o in "${!CLI_COMMANDS[@]}"; do
            [[ "$_o" == "root" ]] && continue
            [[ -v _CLI_HIDDEN_CMD["$_o"] ]] && continue   # 框架内置命令不算"有命令"
            [[ -v _CLI_BUILTIN_CMD["$_o"] ]] && continue
            [[ "$_o" == *.* ]] && { _any_orphan=true; break; }
        done
        if [[ "$_any_orphan" == "false" ]]; then
            echo -e "${CLI_COLOR_BOLD}$(_cli_t available_commands)${CLI_COLOR_RESET}"
            echo "  $(_cli_t no_commands_hint)"
            echo ""
        fi
    fi

    # 兜底：父命令缺失的子命令也要列出来（否则永远"隐身"）
    if [[ "$cmd_path" == "root" ]]; then
        local _orphan _orphan_parent _orphan_list=()
        for _orphan in "${!CLI_COMMANDS[@]}"; do
            [[ "$_orphan" == "root" || "$_orphan" != *.* ]] && continue
            _orphan_parent="${_orphan%.*}"
            [[ -v CLI_COMMANDS["$_orphan_parent"] ]] && continue
            [[ -v _CLI_HIDDEN_CMD["$_orphan"] ]] && continue
            _orphan_list+=("$_orphan")
        done
        if (( ${#_orphan_list[@]} > 0 )); then
            [[ ${#sub_commands[@]} -eq 0 ]] && echo -e "${CLI_COLOR_BOLD}$(_cli_t available_commands)${CLI_COLOR_RESET}"
            mapfile -t _orphan_list < <(printf '%s\n' "${_orphan_list[@]}" | sort)
            for _orphan in "${_orphan_list[@]}"; do
                printf "  %-20s %s %s\n" "$_orphan" "${CLI_COMMAND_DESCRIPTIONS["$_orphan"]}" "($(_cli_t orphan_hint))"
            done
            echo ""
        fi
    fi

    # Flags
    echo -e "${CLI_COLOR_BOLD}$(_cli_t flags)${CLI_COLOR_RESET}"
    local all_flag_keys=() # To store command_path_flag_name keys for sorting

    # Collect flags for the current command
    for key in "${!CLI_FLAGS[@]}"; do
        if [[ "$key" == "${cmd_path}_"* ]]; then
            all_flag_keys+=("$key")
        fi
    done

    # Collect global flags (if not already listed or if it's the root command help)
    for key in "${!CLI_FLAGS[@]}"; do
        if [[ "$key" == "root_"* ]]; then
            local flag_name="${key#root_}"
            local found_local_override=false
            for existing_key in "${all_flag_keys[@]}"; do
                # Check if this global flag is already overridden by a local flag with the same name
                local existing_flag_name="${existing_key##*_}"
                if [[ "$existing_flag_name" == "$flag_name" ]]; then
                    found_local_override=true
                    break
                fi
            done
            if ! $found_local_override; then
                all_flag_keys+=("$key") # Add global flag key
            fi
        fi
    done

    # Sort flags alphabetically by flag name
    local -a _flag_sort_lines=()
    for key in "${all_flag_keys[@]}"; do
        _flag_sort_lines+=("${key##*_}___${key}")
    done
    if (( ${#_flag_sort_lines[@]} > 0 )); then
        mapfile -t all_flag_keys < <(printf '%s\n' "${_flag_sort_lines[@]}" | sort | sed 's/^.*___//')
    else
        all_flag_keys=()
    fi
    unset _flag_sort_lines

    if [[ ${#all_flag_keys[@]} -gt 0 ]]; then
        for flag_key_for_display in "${all_flag_keys[@]}"; do
            local _fk_name="${flag_key_for_display#*_}"
            [[ -v _CLI_HIDDEN_FLAG["$flag_key_for_display"] ]] && continue
            [[ -v _CLI_HIDDEN_FLAG["${cmd_path}_${_fk_name}"] ]] && continue
            local current_flag_name=""
            local current_short_char=""
            local current_default_value=""
            local current_description=""
            local current_type=""
            local current_required=""

            # Determine the correct key for lookup based on the context (current command or root)
            local actual_flag_name_from_key="${flag_key_for_display##*_}"
            local potential_cmd_key="${cmd_path}_${actual_flag_name_from_key}"
            local potential_root_key="root_${actual_flag_name_from_key}"

            if [[ -v CLI_FLAG_DESCRIPTIONS["$potential_cmd_key"] ]]; then
                current_flag_name="${CLI_FLAGS["$potential_cmd_key"]}"
                current_short_char="${CLI_FLAG_SHORT_CHARS["$potential_cmd_key"]}"
                current_default_value="${CLI_FLAG_DEFAULT_VALUES["$potential_cmd_key"]}"
                current_description="${CLI_FLAG_DESCRIPTIONS["$potential_cmd_key"]}"
                current_type="${CLI_FLAG_TYPES["$potential_cmd_key"]}"
                current_required="${CLI_FLAG_REQUIRED["$potential_cmd_key"]}"
            elif [[ -v CLI_FLAG_DESCRIPTIONS["$potential_root_key"] ]]; then
                current_flag_name="${CLI_FLAGS["$potential_root_key"]}"
                current_short_char="${CLI_FLAG_SHORT_CHARS["$potential_root_key"]}"
                current_default_value="${CLI_FLAG_DEFAULT_VALUES["$potential_root_key"]}"
                current_description="${CLI_FLAG_DESCRIPTIONS["$potential_root_key"]}"
                current_type="${CLI_FLAG_TYPES["$potential_root_key"]}"
                current_required="${CLI_FLAG_REQUIRED["$potential_root_key"]}"
            else
                # This should ideally not happen if all_flag_keys are built correctly,
                # but as a safeguard, skip if no info is found.
                continue
            fi

            local flag_str="    "
            if [[ -n "$current_short_char" ]]; then
                flag_str+="-${current_short_char}, "
            else
                flag_str+="    " # Indent for alignment if no short char
            fi
            flag_str+="--${current_flag_name}"

            if [[ "$current_type" == "string" ]]; then
                flag_str+=" <value>"
            fi

            printf "  %-25s %s\n" "$flag_str" "$current_description"

            if [[ -n "$current_default_value" ]]; then
                if [[ "$current_type" == "bool" && "$current_default_value" == "true" ]]; then
                     printf '      %s(default: enabled)%s\n' "$CLI_COLOR_CYAN" "$CLI_COLOR_RESET"
                elif [[ "$current_type" == "bool" && "$current_default_value" == "false" ]]; then
                     printf '      %s(default: disabled)%s\n' "$CLI_COLOR_CYAN" "$CLI_COLOR_RESET"
                else
                    printf "      ${CLI_COLOR_CYAN}(default: %s)${CLI_COLOR_RESET}\n" "$current_default_value"
                fi
            fi
            if [[ "$current_required" == "true" ]]; then
                printf '      %s%s%s\n' "$CLI_COLOR_RED" "$(_cli_t required)" "$CLI_COLOR_RESET"
            fi
        done
    else
        printf '%s\n' "$(_cli_t no_flags)"
    fi
    echo ""

    # 页脚提示：让用户知道怎么拿到 bash 补全（否则功能无从发现）
    if [[ "$cmd_path" == "root" ]]; then
        local _self_name
        _self_name="$(basename "$0")"
        local _hint
        _hint="$(_cli_t completion_hint)"
        _hint="${_hint//<cli>/$_self_name}"
        echo -e "${CLI_COLOR_CYAN}${_hint}${CLI_COLOR_RESET}"
        echo ""
    fi
}



# 退出码契约: 0=成功 2=用法错误 3=配置错误 4=运行时错误 5=内部错误
# shellcheck disable=SC2034  # 退出码契约: 对外提供，供调用方判断
readonly CLI_EX_OK=0 CLI_EX_USAGE=2 CLI_EX_CONFIG=3 CLI_EX_RUNTIME=4 CLI_EX_INTERNAL=5

# 供未知命令提示用：在已注册命令里找最接近的一个（前缀包含 或 编辑距离<=2）
_cli_similar_commands() {
    local target="$1" best="" bestd=99 cmd cand d
    for cmd in "${!CLI_COMMANDS[@]}"; do
        [[ "$cmd" == "root" ]] && continue
        cand="${cmd%%.*}"
        if [[ "$target" == "$cand"* || "$cand" == "$target"* ]]; then
            echo "$cmd"; return 0
        fi
        # 简易编辑距离（仅小写化后比较，长度<12才计算）
        if (( ${#target} < 12 && ${#cand} < 12 )); then
            local a="$target" b="$cand"
            local la=${#a} lb=${#b} i j
            local -a prev row
            for ((j=0;j<=lb;j++)); do prev[j]=$j; done
            for ((i=1;i<=la;i++)); do
                row[0]=$i
                for ((j=1;j<=lb;j++)); do
                    local cost=1
                    [[ "${a:i-1:1}" == "${b:j-1:1}" ]] && cost=0
                    local del=$((prev[j]+1)) ins=$((row[j-1]+1)) sub=$((prev[j-1]+cost))
                    d=$del; (( ins < d )) && d=$ins; (( sub < d )) && d=$sub
                    row[j]=$d
                done
                for ((j=0;j<=lb;j++)); do prev[j]=${row[j]}; done
            done
            d=${prev[lb]}
            if (( d < bestd )); then bestd=$d; best="$cmd"; fi
        fi
    done
    (( bestd <= 2 )) && { echo "$best"; return 0; }
    return 1
}

# 构建 flag 索引（O(1) 查找，替代原来的全表遍历）
_cli_build_flag_index() {
    _CLI_FLAG_INDEX=()
    _CLI_SHORT_INDEX=()
    local key sc
    for key in "${!CLI_FLAGS[@]}"; do
        local fname="${key#*_}"
        _CLI_FLAG_INDEX["$fname"]="${_CLI_FLAG_INDEX["$fname"]:-} ${key}"
        sc="${CLI_FLAG_SHORT_CHARS["$key"]:-}"
        [[ -n "$sc" ]] && _CLI_SHORT_INDEX["$sc"]="${_CLI_SHORT_INDEX["$sc"]:-} ${key}"
    done
}

# 重置解析状态：支持同一进程内多次 cli_run（测试/嵌套）不串味
cli_reset() {
    CLI_CURRENT_COMMAND=""
    CLI_POSITIONAL_ARGS=()
    CLI_PARSED_FLAGS=()
    # shellcheck disable=SC2034  # 供使用者判断 CLI 是否已运行
    CLI_IS_RUNNING=true
    _cli_build_flag_index
}

# Internal function to parse arguments and flags.
# Args: all arguments passed to the main script
_cli_parse_args() {
    local cmd_args=("$@")

    # --version / -V：打印版本并退出（生成的项目同样可用）
    local _varg
    for _varg in "${cmd_args[@]}"; do
        case "$_varg" in
            --version|-V) _cli_print_version; exit "$CLI_EX_OK" ;;
            --) break ;;
        esac
    done

    # Fix: 支持 `cli help <command>` 习惯用法（等价于 `cli <command> --help`）
    if [[ "${cmd_args[0]:-}" == "help" ]]; then
        local help_target="${cmd_args[1]:-root}"
        if [[ -v CLI_COMMANDS["$help_target"] ]]; then
            cli_display_help "$help_target"
        else
            cli_display_help "root"
        fi
        exit 0
    fi

    local cmd_path_candidate="" # Stores the potential command path discovered
    local is_help_requested_via_flag=false
    local cmd_seg_indices=() # Fix: 命令段参数在 argv 中的下标（第二遍跳过它们）

    # First pass: Determine command path candidate and check for --help/ -h early
    for (( i=0; i<${#cmd_args[@]}; i++ )); do
        local arg="${cmd_args[$i]}"
        if [[ "$arg" == "--help" || "$arg" == "-h" ]]; then
            is_help_requested_via_flag=true
            # If help is requested, the command path candidate is what was built so far
            # Or if it's the very first arg, then it implies root help.
            if [[ -z "$cmd_path_candidate" ]]; then
                cmd_path_candidate="root"
            fi
            break # Stop parsing, help requested
        elif [[ "$arg" == --* || "$arg" == -* ]]; then
            # Fix: 命令前的全局/任意已注册 flag 不再中断第一遍扫描
            # （此前 `cli --verbose greet ...` 会因 break 导致命令识别失败）
            local _fname="${arg#--}"; _fname="${_fname#-}"
            _fname="${_fname%%=*}"
            local _ftype="" _k=""
            for _k in "${!CLI_FLAG_TYPES[@]}"; do
                local _suffix="${_k#*_}"
                if [[ "$_suffix" == "$_fname" ]] || \
                   [[ "${#arg}" -eq 2 && "${CLI_FLAG_SHORT_CHARS["$_k"]:-}" == "${arg#-}" ]]; then
                    _ftype="${CLI_FLAG_TYPES["$_k"]}"; break
                fi
            done
            if [[ -z "$_ftype" ]]; then
                break # 未知 flag：留给第二遍报错
            fi
            if [[ "$_ftype" != "bool" && "$arg" != *=* ]] && (( i + 1 < ${#cmd_args[@]} )); then
                i=$((i + 1)) # 跳过 value-type flag 的值
            fi
            continue
        elif [[ "$arg" == "--" ]]; then
            break # Stop at argument separator
        else
            # This segment could be a command path part or a positional argument.
            # We assume it's a command path part until we can't find a matching command.
            local potential_next_cmd_path=""
            if [[ -z "$cmd_path_candidate" ]]; then
                potential_next_cmd_path="$arg"
            else
                potential_next_cmd_path="${cmd_path_candidate}.${arg}"
            fi

            # Check if this potential command path actually exists as a registered command
            # And ensure it looks like a valid command segment (not a random string)
            if [[ "$arg" =~ ^[a-zA-Z0-9_-]+(\.[a-zA-Z0-9_-]+)*$ ]] && \
               { [[ -v CLI_COMMANDS["$potential_next_cmd_path"] ]] || [[ -v _CLI_ALIASES["$potential_next_cmd_path"] ]]; }; then
                cmd_path_candidate="$potential_next_cmd_path"
                cmd_seg_indices+=("$i")
            else
                # This argument is not part of a valid, registered command path.
                # Treat the rest as positional arguments for the command found so far (or root).
                break
            fi
        fi
    done

    # If --help or -h was found, display help for the determined command or root
    if $is_help_requested_via_flag; then
        local target_cmd_for_help="${cmd_path_candidate:-root}" # Default to root if no command candidate found
        cli_display_help "$target_cmd_for_help"
        exit 0
    fi

    # Fix: 未知命令提示（typo 不再静默）；CLI_STRICT=1 时直接失败
    if [[ -z "$cmd_path_candidate" ]]; then
        local _first_pos="" _a
        for _a in "${cmd_args[@]}"; do
            case "$_a" in --*|-*|"") continue ;; *) _first_pos="$_a"; break ;; esac
        done
        if [[ -n "$_first_pos" && ! -v CLI_COMMANDS["$_first_pos"] && "$_first_pos" =~ ^[a-zA-Z0-9_.-]+$ ]]; then
            local _sug
            if _sug=$(_cli_similar_commands "$_first_pos"); then
                echo -e "${CLI_COLOR_YELLOW}Warning: Unknown command '${_first_pos}'. Did you mean '${_sug}'?${CLI_COLOR_RESET}" >&2
            elif [[ "${CLI_STRICT:-0}" == "1" ]]; then
                echo -e "${CLI_COLOR_RED}Error: Unknown command: '${_first_pos}'.${CLI_COLOR_RESET}" >&2
            fi
            if [[ "${CLI_STRICT:-0}" == "1" ]]; then
                cli_display_help "root"
                exit "$CLI_EX_USAGE"
            fi
        fi
    fi

    # Determine the actual command path to execute
    if [[ -z "$cmd_path_candidate" ]]; then
        # No command was explicitly provided, and no help flag was seen.
        # Default to "root" command.
        CLI_CURRENT_COMMAND="root"
    elif [[ -v CLI_COMMANDS["$cmd_path_candidate"] ]]; then
        # A valid command was explicitly provided.
        CLI_CURRENT_COMMAND="$cmd_path_candidate"
    elif [[ -v _CLI_ALIASES["$cmd_path_candidate"] ]]; then
        # 别名 → 真实命令
        CLI_CURRENT_COMMAND="${_CLI_ALIASES["$cmd_path_candidate"]}"
    else
        # Command candidate found but doesn't exist. This should ideally not happen
        # if the first pass logic is robust, but as a safeguard.
        echo -e "${CLI_COLOR_RED}Error: Unknown command: '${cmd_path_candidate}'.${CLI_COLOR_RESET}" >&2
        cli_display_help "root"
        exit 1
    fi


    # 物化继承的持久 flag（祖先命令的 flag 对子命令可用）
    _cli_apply_inherited_flags "$CLI_CURRENT_COMMAND"

    # Initialize parsed flags with empty strings to avoid issues
    # We do this for all potential flags for the current command context (local and global)
    local relevant_flag_keys=()
    for key in "${!CLI_FLAGS[@]}"; do
        if [[ "$key" == "${CLI_CURRENT_COMMAND}_"* ]]; then
            relevant_flag_keys+=("$key")
        elif [[ "$key" == "root_"* ]]; then
            local flag_name="${key#root_}"
            local found_local_override=false
            for local_key in "${!CLI_FLAGS[@]}"; do
                # Check if this global flag is already overridden by a local flag with the same name
                local local_flag_name="${local_key##*_}"
                if [[ "$local_flag_name" == "$flag_name" && "$local_key" == "${CLI_CURRENT_COMMAND}_${local_flag_name}" ]]; then
                    found_local_override=true
                    break
                fi
            done
            if ! $found_local_override; then
                relevant_flag_keys+=("$key")
            fi
        fi
    done

    for registered_key in "${relevant_flag_keys[@]}"; do
        local original_flag_name="${CLI_FLAGS["$registered_key"]}"
        CLI_PARSED_FLAGS["${CLI_CURRENT_COMMAND}_${original_flag_name}"]="" # Initialize with empty string
    done


    # Second pass: Parse flags and positional arguments
    local skip_flags=false
    # Fix: 从 argv[0] 开始扫描（此前从命令后开始，导致 `--global cmd` 的 flag 被跳过不解析）
    for (( i=0; i<${#cmd_args[@]}; i++ )); do
        local arg="${cmd_args[$i]}"
        # 跳过已被识别为命令段的参数
        local _is_cmd_seg=false
        for _si in "${cmd_seg_indices[@]:-}"; do
            [[ "$_si" == "$i" ]] && { _is_cmd_seg=true; break; }
        done
        if [[ "$_is_cmd_seg" == "true" ]]; then continue; fi

        if [[ "$arg" == "--" ]]; then
            skip_flags=true
            continue
        fi

        if $skip_flags; then
            CLI_POSITIONAL_ARGS+=("$arg")
            continue
        fi

        local parsed=false

        # Try to parse as long flag (--flag-name)
        if [[ "$arg" == --* ]]; then
            local flag_name="${arg#--}"
            local flag_value=""
            local original_flag_name="${flag_name}" # Keep original for error messages

            if [[ "$flag_name" =~ = ]]; then
                flag_value="${flag_name#*=}"
                flag_name="${flag_name%%=*}"
            fi

            local flag_key_current_cmd="${CLI_CURRENT_COMMAND}_${flag_name}"
            local flag_key_root="root_${flag_name}"

            local flag_type=""

            if [[ -v CLI_FLAG_TYPES["$flag_key_current_cmd"] ]]; then
                flag_type="${CLI_FLAG_TYPES["$flag_key_current_cmd"]}"
            elif [[ -v CLI_FLAG_TYPES["$flag_key_root"] ]]; then
                flag_type="${CLI_FLAG_TYPES["$flag_key_root"]}"
            fi

            if [[ -z "$flag_type" ]]; then
                echo -e "${CLI_COLOR_RED}Error: Unknown flag: --${original_flag_name}${CLI_COLOR_RESET}" >&2
                cli_display_help "$CLI_CURRENT_COMMAND"
                exit "$CLI_EX_USAGE"
            fi

            case "$flag_type" in
                count)
                    local _ck="${CLI_CURRENT_COMMAND}_${flag_name}"
                    CLI_PARSED_FLAGS["$_ck"]="$(( ${CLI_PARSED_FLAGS["$_ck"]:-0} + 1 ))"
                    _CLI_EXPLICIT["$_ck"]=1 ;;
                bool)
                    if [[ -n "$flag_value" && "$flag_value" != "true" && "$flag_value" != "false" ]]; then
                        echo -e "${CLI_COLOR_RED}Error: Invalid value for boolean flag --${flag_name}. Expected 'true' or 'false'.${CLI_COLOR_RESET}" >&2
                        exit "$CLI_EX_USAGE"
                    fi
                    CLI_PARSED_FLAGS["${CLI_CURRENT_COMMAND}_${flag_name}"]="${flag_value:-true}"
                    _CLI_EXPLICIT["${CLI_CURRENT_COMMAND}_${flag_name}"]=1 ;;
                *)
                    local _val="${flag_value}"
                    if [[ -z "$_val" ]]; then
                        if (( i + 1 < ${#cmd_args[@]} )) && [[ "${cmd_args[$((i+1))]}" != --* && "${cmd_args[$((i+1))]}" != -* ]]; then
                            _val="${cmd_args[$((i+1))]}"
                            i=$((i + 1))
                        else
                            echo -e "${CLI_COLOR_RED}Error: Flag '--${flag_name}' requires a value.${CLI_COLOR_RESET}" >&2
                            cli_display_help "$CLI_CURRENT_COMMAND"
                            exit "$CLI_EX_USAGE"
                        fi
                    fi
                    if ! _cli_validate_flag_value "$flag_type" "$flag_name" "$_val"; then
                        exit "$CLI_EX_USAGE"
                    fi
                    local _tk="${CLI_CURRENT_COMMAND}_${flag_name}"
                    if [[ "$flag_type" == "slice" && -n "${CLI_PARSED_FLAGS["$_tk"]:-}" ]]; then
                        CLI_PARSED_FLAGS["$_tk"]="${CLI_PARSED_FLAGS["$_tk"]},${_val}"
                    else
                        CLI_PARSED_FLAGS["$_tk"]="$_val"
                    fi
                    _CLI_EXPLICIT["$_tk"]=1 ;;
            esac
            parsed=true
        # Try to parse as short flag (-f)
        elif [[ "$arg" == -* && "$arg" != "-" ]]; then
            # Fix: 支持 `-n=value`（此前只有 `-n value` 与 `-nvalue`）
            if [[ "${arg#-}" =~ ^[A-Za-z]=.+$ ]]; then
                local _sk="${arg%%=*}"        # -n
                local _sv="${arg#*=}"        # value
                local _sc="${_sk#-}"         # n
                local _sfound="" _stype=""
                for _k in "${!CLI_FLAG_SHORT_CHARS[@]}"; do
                    if [[ "${CLI_FLAG_SHORT_CHARS["$_k"]}" == "$_sc" ]] && \
                       { [[ "$_k" == "${CLI_CURRENT_COMMAND}_"* ]] || [[ "$_k" == root_* ]]; }; then
                        _sfound="${_k#*_}"; _stype="${CLI_FLAG_TYPES["$_k"]}"; break
                    fi
                done
                if [[ -n "$_sfound" ]]; then
                    CLI_PARSED_FLAGS["${CLI_CURRENT_COMMAND}_${_sfound}"]="$_sv"
_CLI_EXPLICIT["${CLI_CURRENT_COMMAND}_${_sfound}"]=1
                    parsed=true
                    arg="" # 消费掉，跳过常规短flag处理
                fi
            fi
            [[ -n "$arg" ]] || continue
            local short_chars="${arg#-}"
            for ((j=0; j<${#short_chars}; j++)); do
                local char="${short_chars:$j:1}"
                local found_flag_name=""
                local found_flag_type=""

                # 索引查找：优先当前命令，再回退全局（O(1)，替代全表遍历）
                local _cand
                for _cand in ${_CLI_SHORT_INDEX["$char"]:-}; do
                    if [[ "$_cand" == "${CLI_CURRENT_COMMAND}_"* ]]; then
                        found_flag_name="${_cand#"${CLI_CURRENT_COMMAND}"_}"
                        found_flag_type="${CLI_FLAG_TYPES["$_cand"]}"
                        break
                    fi
                done
                if [[ -z "$found_flag_name" ]]; then
                    for _cand in ${_CLI_SHORT_INDEX["$char"]:-}; do
                        if [[ "$_cand" == "root_"* ]]; then
                            found_flag_name="${_cand#root_}"
                            found_flag_type="${CLI_FLAG_TYPES["$_cand"]}"
                            break
                        fi
                    done
                fi

                if [[ -z "$found_flag_name" ]]; then
                    echo -e "${CLI_COLOR_RED}Error: Unknown short flag: -${char}${CLI_COLOR_RESET}" >&2
                    cli_display_help "$CLI_CURRENT_COMMAND"
                    exit "$CLI_EX_USAGE"
                fi

                case "$found_flag_type" in
                    count)
                        local _ck2="${CLI_CURRENT_COMMAND}_${found_flag_name}"
                        CLI_PARSED_FLAGS["$_ck2"]="$(( ${CLI_PARSED_FLAGS["$_ck2"]:-0} + 1 ))"
                        _CLI_EXPLICIT["$_ck2"]=1 ;;
                    bool)
                        CLI_PARSED_FLAGS["${CLI_CURRENT_COMMAND}_${found_flag_name}"]="true"
                        _CLI_EXPLICIT["${CLI_CURRENT_COMMAND}_${found_flag_name}"]=1 ;;
                    *)
                        if (( j + 1 < ${#short_chars} )); then
                            echo -e "${CLI_COLOR_RED}Error: Flag '-${char}' requires a value and must be the last in a short flag group.${CLI_COLOR_RESET}" >&2
                            exit "$CLI_EX_USAGE"
                        fi
                        if (( i + 1 < ${#cmd_args[@]} )) && [[ "${cmd_args[$((i+1))]}" != --* && "${cmd_args[$((i+1))]}" != -* ]]; then
                            local _nv2="${cmd_args[$((i+1))]}"
                            if ! _cli_validate_flag_value "$found_flag_type" "$found_flag_name" "$_nv2"; then
                                exit "$CLI_EX_USAGE"
                            fi
                            local _tk2="${CLI_CURRENT_COMMAND}_${found_flag_name}"
                            if [[ "$found_flag_type" == "slice" && -n "${CLI_PARSED_FLAGS["$_tk2"]:-}" ]]; then
                                CLI_PARSED_FLAGS["$_tk2"]="${CLI_PARSED_FLAGS["$_tk2"]},${_nv2}"
                            else
                                CLI_PARSED_FLAGS["$_tk2"]="$_nv2"
                            fi
                            _CLI_EXPLICIT["$_tk2"]=1
                            i=$((i + 1))
                        else
                            echo -e "${CLI_COLOR_RED}Error: Flag '-${char}' requires a value.${CLI_COLOR_RESET}" >&2
                            cli_display_help "$CLI_CURRENT_COMMAND"
                            exit "$CLI_EX_USAGE"
                        fi ;;
                esac
            done
            parsed=true
        fi

        if ! $parsed; then
            CLI_POSITIONAL_ARGS+=("$arg")
        fi
    done
}

# Internal function to apply default flag values and validate required flags.
_cli_apply_defaults_and_validate() {
    local cmd_path="$CLI_CURRENT_COMMAND"

    # 环境变量绑定：命令行 > 环境变量 > 默认值（显式设置的 flag 不被覆盖）
    local _eb_key _eb_flag _eb_var _eb_val
    for _eb_key in "${!_CLI_ENV_BIND[@]}"; do
        [[ "$_eb_key" == "${cmd_path}_"* ]] || continue
        _eb_flag="${_eb_key#"${cmd_path}"_}"
        [[ -v _CLI_EXPLICIT["${cmd_path}_${_eb_flag}"] ]] && continue
        _eb_var="${_CLI_ENV_BIND["$_eb_key"]}"
        _eb_val="${!_eb_var:-}"
        if [[ -n "$_eb_val" ]]; then
            # 环境变量来的值同样要做类型校验（否则 FOO=abc 能绕过 int 检查）
            local _eb_type="${CLI_FLAG_TYPES["${cmd_path}_${_eb_flag}"]:-string}"
            if ! _cli_validate_flag_value "$_eb_type" "$_eb_flag" "$_eb_val"; then
                echo -e "${CLI_COLOR_RED}（来源：环境变量 ${_eb_var}）${CLI_COLOR_RESET}" >&2
                exit "$CLI_EX_USAGE"
            fi
            CLI_PARSED_FLAGS["${cmd_path}_${_eb_flag}"]="$_eb_val"
        fi
    done

    # Collect all relevant flag keys (for current command and global)
    local relevant_flag_keys=()
    for key in "${!CLI_FLAGS[@]}"; do
        if [[ "$key" == "${cmd_path}_"* ]]; then
            relevant_flag_keys+=("$key")
        elif [[ "$key" == "root_"* ]]; then
            local flag_name="${key#root_}"
            local found_local_override=false
            for local_key in "${!CLI_FLAGS[@]}"; do
                # Check if this global flag is already overridden by a local flag with the same name
                local local_flag_name="${local_key##*_}"
                if [[ "$local_flag_name" == "$flag_name" && "$local_key" == "${cmd_path}_${local_flag_name}" ]]; then
                    found_local_override=true
                    break
                fi
            done
            if ! $found_local_override; then
                relevant_flag_keys+=("$key")
            fi
        fi
    done

    for registered_key in "${relevant_flag_keys[@]}"; do
        local original_flag_name="${CLI_FLAGS["$registered_key"]}"
        local full_flag_key="${CLI_CURRENT_COMMAND}_${original_flag_name}" # Key for CLI_PARSED_FLAGS

        # If flag was not parsed, set its default value
        if [[ -z "${CLI_PARSED_FLAGS["$full_flag_key"]}" ]]; then
            local default_value="${CLI_FLAG_DEFAULT_VALUES["$registered_key"]}"
            if [[ -n "$default_value" ]]; then
                CLI_PARSED_FLAGS["$full_flag_key"]="$default_value"
            fi
        fi

        # Validate required flags
        local is_required="${CLI_FLAG_REQUIRED["$registered_key"]}"
        if [[ "$is_required" == "true" ]]; then
            if [[ -z "${CLI_PARSED_FLAGS["$full_flag_key"]}" ]]; then
                echo -e "${CLI_COLOR_RED}Error: Required flag --${original_flag_name} not set for command context '${cmd_path}'.${CLI_COLOR_RESET}" >&2
                cli_display_help "$cmd_path"
                exit "$CLI_EX_USAGE"
            fi
        fi
    done
}

# Main entry point for the CLI framework.
# Args: all arguments passed to the main script (e.g., "$@")
# 互斥组校验：同组内最多一个 flag 被显式设置
_cli_validate_flag_groups() {
    local cmd="$1" key f found=0
    for key in "${!_CLI_FLAG_GROUP[@]}"; do
        [[ "$key" == "${cmd}_"* ]] || continue
        found=0
        for f in ${_CLI_FLAG_GROUP["$key"]}; do
            local rk="${cmd}_${f}"
            # 仅当与默认值不同才算"显式设置"
            local cur="${CLI_PARSED_FLAGS[$rk]:-}"
            local def="${CLI_FLAG_DEFAULT_VALUES[$rk]:-}"
            [[ -n "$cur" && "$cur" != "$def" ]] && found=$((found+1))
        done
        if (( found > 1 )); then
            echo -e "${CLI_COLOR_RED}Error: flags [${_CLI_FLAG_GROUP["$key"]}] are mutually exclusive.${CLI_COLOR_RESET}" >&2
            return 1
        fi
    done
    return 0
}

# 位置参数数量校验
_cli_validate_args() {
    local cmd="$1"
    local spec="${_CLI_ARG_SPEC[$cmd]:-}"
    [[ -z "$spec" ]] && return 0
    local min="${spec%%:*}" max="${spec#*:}"
    local n=${#CLI_POSITIONAL_ARGS[@]}
    if (( n < min )); then
        echo -e "${CLI_COLOR_RED}Error: '${cmd}' requires at least ${min} argument(s), got ${n}.${CLI_COLOR_RESET}" >&2
        return 1
    fi
    if [[ "$max" != "-" ]] && (( n > max )); then
        echo -e "${CLI_COLOR_RED}Error: '${cmd}' accepts at most ${max} argument(s), got ${n}.${CLI_COLOR_RESET}" >&2
        return 1
    fi
    return 0
}

cli_run() {
    # 内部补全：原样接收参数，不做 flag 解析
    if [[ "${1:-}" == "__complete" ]]; then
        shift
        cli__complete_func "$@"
        return $?
    fi
    cli_reset
    _cli_parse_args "$@"

    # 可观测性：把全局 flag 映射为日志级别；--trace 打开 set -x
    if [[ "$(cli_get_global_flag quiet)" == "true" ]]; then
        CLI_LOG_LEVEL=0
    elif [[ "$(cli_get_global_flag verbose)" == "true" ]]; then
        CLI_LOG_LEVEL=2
    fi
    if [[ "$(cli_get_global_flag trace)" == "true" ]]; then
        CLI_LOG_LEVEL=3
        set -x
    fi
    # --generate-completion：输出 bash 补全脚本后退出
    if [[ "$(cli_get_global_flag generate-completion)" == "true" ]]; then
        _cli_emit_completion
        exit "$CLI_EX_OK"
    fi

    # 弃用提示
    _cli_check_deprecation "$CLI_CURRENT_COMMAND"

    # 互斥组与位置参数校验（失败即用法错误 rc2）
    if ! _cli_validate_flag_groups "$CLI_CURRENT_COMMAND"; then
        cli_display_help "$CLI_CURRENT_COMMAND"
        exit "$CLI_EX_USAGE"
    fi
    if ! _cli_validate_args "$CLI_CURRENT_COMMAND"; then
        cli_display_help "$CLI_CURRENT_COMMAND"
        exit "$CLI_EX_USAGE"
    fi
    _cli_apply_defaults_and_validate

    local func_to_execute="${CLI_COMMANDS["$CLI_CURRENT_COMMAND"]}"

    if [[ -z "$func_to_execute" ]]; then
        echo -e "${CLI_COLOR_RED}Error: Internal error: Command '${CLI_CURRENT_COMMAND}' function not found.${CLI_COLOR_RESET}" >&2
        cli_display_help "root"
        exit 1
    fi

    # PreRun hooks（root → 当前命令）
    _cli_run_hooks pre "$CLI_CURRENT_COMMAND"

    # Execute the command function with positional arguments
    "$func_to_execute" "${CLI_POSITIONAL_ARGS[@]}"
    local _cli_rc=$?

    # PostRun hooks（当前命令 → root）
    _cli_run_hooks post "$CLI_CURRENT_COMMAND"
    return "$_cli_rc"
}

# 生成 bash 补全脚本
_cli_emit_completion() {
    local bin fn
    bin="$(basename "$0")"           # 实际执行名（保留 .sh）
    fn="${bin//[^a-zA-Z0-9_]/_}"     # 合法函数名
    printf '%s\n' \
        "# bash completion for ${bin} (generated by bash-cli)" \
        "_${fn}_completion() {" \
        "    local IFS=\$'\\n'" \
        "    local _bin=\"${bin}\"" \
        "    [[ -x \"./${bin}\" ]] && _bin=\"./${bin}\"" \
        "    COMPREPLY=( \$(\"\$_bin\" __complete \"\${COMP_WORDS[@]:1:COMP_CWORD}\" 2>/dev/null) )" \
        "}" \
        "complete -o nosort -o bashdefault -o default -F _${fn}_completion ${bin}"
}

# 内部补全命令（隐藏）：根据已输入片段输出候选
cli__complete_func() {
    local -a words=("$@")
    local cur="" path="root" i w cand
    (( ${#words[@]} > 0 )) && cur="${words[${#words[@]}-1]}"
    for ((i=0; i<${#words[@]}-1; i++)); do
        w="${words[$i]}"
        [[ "$w" == -* ]] && continue
        if [[ "$path" == "root" ]]; then cand="$w"; else cand="${path}.${w}"; fi
        if [[ -v CLI_COMMANDS["$cand"] ]]; then path="$cand"
        elif [[ -v _CLI_ALIASES["$cand"] ]]; then path="${_CLI_ALIASES["$cand"]}"
        fi
    done

    local -a out=()
    local k fl sc parent
    if [[ "$cur" != -* ]]; then
        for k in "${!CLI_COMMANDS[@]}"; do
            [[ "$k" == "root" ]] && continue
            [[ -v _CLI_HIDDEN_CMD["$k"] ]] && continue
            if [[ "$k" == *.* ]]; then parent="${k%.*}"; else parent="root"; fi
            [[ "$parent" == "$path" ]] || continue
            [[ -n "$cur" && "${k##*.}" != "$cur"* ]] && continue
            out+=("${k##*.}")
        done
    fi
    if [[ -z "$cur" || "$cur" == -* ]]; then
        for k in "${!CLI_FLAGS[@]}"; do
            [[ -v _CLI_HIDDEN_FLAG["$k"] ]] && continue
            [[ "${k%_*}" == "$path" || "${k%_*}" == "root" ]] || continue
            fl="--${k#*_}"
            [[ -n "$cur" && "$fl" != "$cur"* ]] || out+=("$fl")
            sc="${CLI_FLAG_SHORT_CHARS["$k"]:-}"
            [[ -n "$sc" ]] || continue
            fl="-$sc"
            [[ -n "$cur" && "$fl" != "$cur"* ]] || out+=("$fl")
        done
    fi
    (( ${#out[@]} == 0 )) && return 0
    printf '%s\n' "${out[@]}" | awk '!seen[$0]++'
}

# --- Code Generation Tool Functions ---

# Displays help for the bash-cli.sh generator itself.
_cli_generator_display_help() {
    echo -e "${CLI_COLOR_BOLD}Usage: ${CLI_COLOR_BLUE}bash-cli.sh${CLI_COLOR_BOLD} <command> [options]${CLI_COLOR_RESET}"
    echo -e "       ${CLI_COLOR_CYAN}v${CLI_BASH_CLI_VERSION}${CLI_COLOR_RESET}"
    echo ""
    echo -e "${CLI_COLOR_BOLD}$(_cli_t description)${CLI_COLOR_RESET}"
    echo "  A command-line tool for generating Bash CLI projects and commands."
    echo ""
    echo -e "${CLI_COLOR_BOLD}$(_cli_t available_commands)${CLI_COLOR_RESET}"
    printf "  %-20s %s\n" "init <main_script_name>" "Initializes a new Bash CLI project."
    printf "  %-20s %s\n" "add <command_path>" "Generates a new command boilerplate."
    printf "  %-25s %s\n" "bundle <main_script_name>" "The path to your main CLI script (e.g., './mycli.sh')."
    printf "  %-25s %s\n" "upgrade [main-script]" "Refresh the framework copy inside an existing project."

    printf "  %-25s %s\n" "version" "Show bash-cli.sh version."
    echo ""
    echo -e "${CLI_COLOR_BOLD}$(_cli_t flags)${CLI_COLOR_RESET}"
    printf "  %-25s %s\n" "    -h, --help" "Show help for generator command."
    printf "  %-25s %s\n" "    -V, --version" "Show bash-cli.sh version."
    echo ""
    echo -e "${CLI_COLOR_BOLD}$(_cli_t command_options)${CLI_COLOR_RESET}"
    echo "  init options:"
    printf "    %-25s %s\n" "--commands-dir <dir>" "Specify the directory for command files (default: commands)."
    echo ""
    echo "  add options:"
    printf "    %-25s %s\n" "--commands-dir <dir>" "Specify the directory for command files (default: commands)."
    printf "    %-25s %s\n" "--main-script <path>" "Specify the main CLI script to update (default: auto-detected)."
    echo ""
    echo "  bundle options:"
    printf "    %-25s %s\n" "--output <file>" "Specify the output bundled file name (default: <main_script_name>-bundled.sh)."
    printf "    %-25s %s\n" "--keep-shebang" "Keep the shebang (#!/usr/bin/env bash) from the main script in the bundled output."
    printf "    %-25s %s\n" "-h, --help" "Show this help message."
    echo ""
}

# Main bundling function.
# Args: <main_script_name> [--output <file>] [--keep-shebang]
_cli_generator_bundle() {
    local main_script_name="$1" # Positional argument 1 is the main script name
    local output_file=""
    local keep_shebang="false"

    # Parse arguments for bundler command
    # Use shift to consume main_script_name first
    shift # Consume the main_script_name from "$@"
    while (( "$#" )); do
        case "$1" in
            --output)
                if [[ -n "$2" ]]; then output_file="$2"; shift 2;  fi
                ;;
            --keep-shebang)
                keep_shebang="true"; shift
                ;;
            -h|--help)
                _bundler_display_help_message; return 0
                ;;
            -*) # Unknown flag for bundler command
                _bundler_log_error "Unknown flag for bundler: $1"; return 1
                ;;
            *) # Positional argument (should not happen if main_script_name is handled first)
                _bundler_log_error "Unexpected argument for bundler: $1"; return 1
                ;;
        esac
    done

    if [[ -z "$main_script_name" ]]; then
        _bundler_log_error "Bundler requires exactly one argument: <main_script_name>."
        _bundler_display_help_message
        return 1
    fi


    if [[ "$main_script_name" == "-h|--help" ]]; then
        _bundler_display_help_message
        return 0
    fi

    if [[ ! -f "$main_script_name" ]]; then
        _bundler_log_error "The $main_script_name not exist."
        _bundler_display_help_message
        return 1
    fi

    # Resolve the main script path relative to the current working directory.
    # For the main script, we will try to resolve it directly.
    local current_working_dir
    current_working_dir="$(pwd -P 2>/dev/null)" # Get the physical current working directory, suppress errors
    if [[ -z "$current_working_dir" ]]; then
        _bundler_log_error "Could not determine current working directory. Please ensure read/execute permissions."
        return 1
    fi

    local main_script_abs_path=""
    # First, try to resolve mycli.sh relative to the current directory directly
    if [[ -f "${current_working_dir}/${main_script_name}" ]]; then
        main_script_abs_path=$(_bundler_get_abs_path "${current_working_dir}/${main_script_name}" "/") # Pass root as base dir
    fi

    # Fallback if direct resolution failed (e.g. if mycli.sh is a symlink or complex path)
    if [[ -z "$main_script_abs_path" ]]; then
        main_script_abs_path=$(_bundler_get_abs_path "$main_script_name" "$current_working_dir")
    fi

    if [[ -z "$main_script_abs_path" ]]; then
        _bundler_log_error "Main script not found: '$main_script_name' (resolved to empty path). Please ensure the file exists and has read/execute permissions, or try using an absolute path for it."
        return 1
    fi


    if [[ -z "$output_file" ]]; then
        output_file="${main_script_name%.sh}-bundled.sh" # Default output file
    fi

    # Reset global bundler variables for each bundle operation
    _BUNDLER_PROCESSED_FILES=()
    _BUNDLER_CONTENT_QUEUE=()
    _BUNDLER_CLI_RUN_LINE=""

    _bundler_log_info "Starting bundling from '${main_script_name}' to '${output_file}'..."

    # Determine the absolute path to bash-cli.sh
    # We need to find bash-cli.sh relative to where this bundler script is located.
    # Use $BASH_SOURCE[0] to get the path to the currently executing script.
    local bundler_script_path="${BASH_SOURCE[0]}"
    local bundler_script_dir
    bundler_script_dir="$(_bundler_get_abs_path "$bundler_script_path" "$current_working_dir")" # 绝对路径
    bundler_script_dir="${bundler_script_dir%/*}"
    if [[ -z "$bundler_script_dir" ]]; then
        _bundler_log_error "Could not determine bundler script's directory. Cannot locate 'bash-cli.sh'."
        return 1
    fi

    local bash_cli_path
    bash_cli_path=$(_bundler_get_abs_path "bash-cli.sh" "$bundler_script_dir") # Try to find bash-cli.sh in bundler's dir
    if [[ -z "$bash_cli_path" ]]; then
        _bundler_log_error "Could not find 'bash-cli.sh'. Please ensure it's in the same directory as the bundler ('$bundler_script_dir'), or provide its absolute path within the bundler logic."
        return 1
    fi


    # --- Step 1: Write initial shebang and header ---
    # 原子写入：先写临时文件，成功后 mv 替换（中断不留半成品）
    local _tmp_out
    _tmp_out="$(mktemp "${output_file}.XXXXXX")" || { _bundler_log_error "无法创建临时文件"; return 1; }
    cleanup_bundle() { [[ -f "$_tmp_out" ]] && rm -f "$_tmp_out"; }
    trap cleanup_bundle RETURN
    exec 3>"$_tmp_out" || { _bundler_log_error "Could not open output file '$output_file' for writing."; return 1; }

    if [[ "$keep_shebang" == "true" ]]; then
        local main_shebang_line=""
        # Read the actual shebang from the main script
        if IFS= read -r first_line < "$main_script_abs_path"; then
            if [[ "$first_line" =~ ^#\!.* ]]; then # Be more general with shebang regex
                main_shebang_line="$first_line"
            fi
        fi
        echo "${main_shebang_line:-#!/usr/bin/env bash}" >&3 # Use main shebang or default
    else
        echo "#!/usr/bin/env bash" >&3
        echo "# Generated by bash-cli.sh bundler v${CLI_BASH_CLI_VERSION} at $(date +%Y%m%d%H%M%S)" >&3
    fi
    echo "" >&3 # Add a newline after shebang/header

    # --- Step 2: Include core bash-cli.sh framework functions ---
    # This ensures fundamental functions like cli_register_command are available early.
    _bundler_log_info "Including core bash-cli.sh framework definitions from '$bash_cli_path'..."
    echo "# --- Core bash-cli.sh Framework Definitions ---" >&3
    local in_framework_section=false
    while IFS= read -r line || [[ -n "$line" ]]; do
        # Start at "Global Configuration" and stop before "Code Generation Tool Functions"
        if [[ "$line" =~ ^#\ ---[[:space:]]Global[[:space:]]Configuration[[:space:]]and[[:space:]]Variables[[:space:]]--- ]]; then
            in_framework_section=true
        fi
        if [[ "$line" =~ ^#\ ---[[:space:]]Code[[:space:]]Generation[[:space:]]Tool[[:space:]]Functions[[:space:]]--- ]]; then
            in_framework_section=false
            break # Stop reading, we've passed the core framework
        fi

        if $in_framework_section; then
            # Do NOT include the initial shebang of bash-cli.sh itself
            if [[ ! "$line" =~ ^#\!.* ]]; then # General shebang check
                echo "$line" >&3
            fi
        fi
    done < "$bash_cli_path"
    echo "" >&3 # Add a newline after framework content


    # --- Step 3: Recursively queue the main script and its sources ---
    # This populates _BUNDLER_CONTENT_QUEUE with files in dependency order.
    _bundler_log_info "Scanning main script and its dependencies..."
    local main_script_dir
    main_script_dir="${main_script_abs_path%/*}"
    if ! _bundler_extract_and_queue_content "$main_script_abs_path" "$main_script_dir" "true"; then
        _bundler_log_error "Bundling failed during dependency scanning."
        exec 3>&- # Close file descriptor
        return 1
    fi

    # _bundler_log_info "Bundling queue (order of inclusion):"
    # for f in "${_BUNDLER_CONTENT_QUEUE[@]}"; do
    #     _bundler_log_info "  - $(basename "$f")"
    # done


    # --- Step 4: Write content of all queued files to the output file ---
    # Loop through the topologically sorted queue
    for file_to_bundle in "${_BUNDLER_CONTENT_QUEUE[@]}"; do
        echo -e "\n# --- Content from: $(basename "$file_to_bundle") (${file_to_bundle}) ---" >&3

        local current_file_is_main_script=false
        if [[ "$file_to_bundle" == "$main_script_abs_path" ]]; then
            current_file_is_main_script=true
        fi

        # Read each file and filter out shebangs, source lines, and the final cli_run from the main script.
        while IFS= read -r line || [[ -n "$line" ]]; do
            # 1. Skip shebangs in all files
            if [[ "$line" =~ ^#\!.* ]]; then
                continue
            fi
            # 2. Skip source/dot commands as content is already bundled
            local temp_sourced_path
            temp_sourced_path=$(_bundler_get_sourced_path "$line")
            if [[ -n "$temp_sourced_path" ]]; then
                continue
            fi

            # 3. Capture the cli_run "$@" line from the main script only, and defer its writing.
            if $current_file_is_main_script && [[ "$line" =~ ^[[:space:]]*cli_run[[:space:]]+\"\$@\"[[:space:]]*$ ]]; then
                _BUNDLER_CLI_RUN_LINE="$line"
                continue # Do not write it yet
            fi
            echo "$line" >&3
        done < "$file_to_bundle"
    done

    # --- Step 5: Finally, append the cli_run "$@" line if found in the main script ---
    if [[ -n "$_BUNDLER_CLI_RUN_LINE" ]]; then
        echo -e "\n# --- Main CLI Execution ---" >&3
        echo "$_BUNDLER_CLI_RUN_LINE" >&3
    else
        _bundler_log_warn "No 'cli_run \"\$@\"' line found in the main script '$main_script_name'. The bundled script might not execute as expected."
        echo -e "\n# Warning: No 'cli_run \"\$@\"' line found in the original main script. Add it manually if needed." >&3
    fi

    exec 3>&- # Close output file descriptor
    # 原子落盘：临时文件加可执行位后 mv 替换（中断不留半成品，权限正确）
    chmod +x "$_tmp_out"
    mv -f "$_tmp_out" "$output_file"

    _bundler_log_success "Bundling complete: '${output_file}'"
    return 0
}

# --- Help Message for the Bundler ---
_bundler_display_help_message() {
    echo -e "${CLI_COLOR_BOLD}Usage: $(basename "$0") <main_script_name> [options]${CLI_COLOR_RESET}"
    echo ""
    echo -e "${CLI_COLOR_BOLD}$(_cli_t description)${CLI_COLOR_RESET}"
    echo "  Bundles a Bash CLI main script and all its 'source'd dependencies into a single, standalone executable."
    echo ""
    echo -e "${CLI_COLOR_BOLD}ARGUMENTS:${CLI_COLOR_RESET}"
    printf "  %-25s %s\n" "<main_script_name>" "The path to your main CLI script (e.g., './mycli.sh')."
    echo ""
    echo -e "${CLI_COLOR_BOLD}OPTIONS:${CLI_COLOR_RESET}"
    printf "  %-25s %s\n" "--output <file>" "Specify the output bundled file name (default: <main_script_name>-bundled.sh)."
    printf "  %-25s %s\n" "--keep-shebang" "Keep the shebang (#!/usr/bin/env bash) from the main script in the bundled output."
    printf "  %-25s %s\n" "-h, --help" "Show this help message."
    echo ""
    echo -e "${CLI_COLOR_BOLD}Example:${CLI_COLOR_RESET}"
    echo "  $(basename "$0") mycli.sh --output mycli-bundle.sh"
    echo "  $(basename "$0") main.sh --keep-shebang"
    echo ""
}

# Init command for bash-cli.sh itself.
# Args: <main_script_name> [--commands-dir <dir>]
_cli_generator_init() {
    local main_script_name=""
    local commands_dir="commands"

    # 暂不支持在子目录创建（source 路径与框架副本会错位），给出明确指引
    case "${1:-}" in
        */*)
            echo -e "${CLI_COLOR_RED}Error: init 目前只支持在当前目录创建（不支持带路径的主脚本名）${CLI_COLOR_RESET}" >&2
            echo "  例：cd /path/to/project && bash-cli.sh init mycli.sh" >&2
            exit 2
            ;;
    esac

    local parsed_positional_init=() # For parsing positional args specific to init

    # Parse arguments for init command
    while (( "$#" )); do
        case "$1" in
            --commands-dir)
                if [[ "$2" ]]; then
                    commands_dir="$2"
                    shift 2
                else
                    echo -e "${CLI_COLOR_RED}Error: --commands-dir requires an argument.${CLI_COLOR_RESET}" >&2
                    exit 1
                fi
                ;;
            -h|--help)
                _cli_generator_display_help
                exit 0
                ;;
            -*) # Unknown flag for init command
                echo -e "${CLI_COLOR_RED}Error: Unknown flag for 'init' command: $1${CLI_COLOR_RESET}" >&2
                exit "$CLI_EX_USAGE"
                ;;
            *) # Positional argument
                parsed_positional_init+=("$1")
                shift
                ;;
        esac
    done

    if [[ "${#parsed_positional_init[@]}" -gt 1 ]]; then
        echo -e "${CLI_COLOR_RED}Error: Too many positional arguments for 'init' command. Expected: <main_script_name>${CLI_COLOR_RESET}" >&2
        _cli_generator_display_help
        exit 1
    fi
    main_script_name="${parsed_positional_init[0]}"

    if [[ -z "$main_script_name" ]]; then
        echo -e "${CLI_COLOR_RED}Error: 'init' command requires <main_script_name>.${CLI_COLOR_RESET}" >&2
        _cli_generator_display_help
        exit 1
    fi

    mkdir -p "$commands_dir"

    # Create main CLI script
    cat << EOF > "$main_script_name"
#!/usr/bin/env bash
# Main CLI script for ${main_script_name}

# Ensure Bash 4.x+ for associative arrays
if [[ -z "\${BASH_VERSINFO}" || "\${BASH_VERSINFO[0]}" -lt 4 ]]; then
    echo "Error: This CLI requires Bash 4.x or higher." >&2
    exit 1
fi

# 解析脚本真实目录（支持 ~/bin 之类的符号链接安装）
_cli_self="\${BASH_SOURCE[0]}"
while [ -L "\$_cli_self" ]; do
    _cli_link="\$(readlink "\$_cli_self")"
    case "\$_cli_link" in
        /*) _cli_self="\$_cli_link" ;;
        *)  _cli_self="\$(cd -P "\$(dirname "\$_cli_self")" && pwd)/\$_cli_link" ;;
    esac
done
CLI_HOME="\$(cd -P "\$(dirname "\$_cli_self")" && pwd)"

# Include the bash-cli.sh framework
source "\${CLI_HOME}/bash-cli.sh"

# 本 CLI 的版本号（--version 会打印；按需修改）
CLI_TOOL_VERSION="0.1.0"

# Register global flags (e.g., verbose)
cli_register_global_flag \\
    "verbose" \\
    "v" \\
    "false" \\
    "Enable verbose output." \\
    "bool" \\
    "false"

# Source command files (root command should be sourced first for default behavior)
source "\${CLI_HOME}/${commands_dir}/root.sh"

# !!! IMPORTANT: Source your additional command files here !!!
# Example: source "\${CLI_HOME}/${commands_dir}/user.sh"
# Example: source "\${CLI_HOME}/${commands_dir}/user.add.sh" # New style for sub-commands


# Run the CLI
cli_run "\$@"
EOF
    chmod +x "$main_script_name"
    echo -e "${CLI_COLOR_GREEN}Created main CLI script: ${main_script_name}${CLI_COLOR_RESET}"

    # 把框架拷贝到项目目录：生成的脚本以 source "${CLI_HOME}/bash-cli.sh" 引用，
    # 因此即使 bash-cli.sh 从 PATH 调用，项目也必须是自包含的（单文件分发友好）
    local _fw_src="${BASH_SOURCE[0]}"
    local _fw_dst="./bash-cli.sh"
    if [[ -f "$_fw_src" ]]; then
        if [[ ! -f "$_fw_dst" ]] || ! cmp -s "$_fw_src" "$_fw_dst" 2>/dev/null; then
            if cp -f "$_fw_src" "$_fw_dst" 2>/dev/null; then
                chmod +x "$_fw_dst"
                echo -e "${CLI_COLOR_GREEN}Copied framework: ${_fw_dst}${CLI_COLOR_RESET}"
            else
                echo -e "${CLI_COLOR_YELLOW}Warning: 未能拷贝框架到 ${_fw_dst}，请手动复制 bash-cli.sh${CLI_COLOR_RESET}" >&2
            fi
        fi
    fi

    # Create root command file
    cat << EOF > "${commands_dir}/root.sh"
#!/usr/bin/env bash

# Root command function, executed when no specific command is provided.
cli_root_func() {
    # If no command is provided, or help is requested without a specific target,
    # this function will be called.
    # The framework handles positional arguments being passed here if they are not
    # flags or command names.
    if [[ "\${#CLI_POSITIONAL_ARGS[@]}" -gt 0 ]]; then
        echo -e "${CLI_COLOR_YELLOW}Warning: Unexpected positional arguments for root command: \${CLI_POSITIONAL_ARGS[@]}${CLI_COLOR_RESET}" >&2
    fi
    cli_display_help "root"
}

# Register the root command.
# An empty string "" for command path indicates the root command.
cli_register_command \\
    "" \\
    "cli_root_func" \\
    "Display help information." \\
    "This is the default command, displaying overall help when no command is specified." \\
    "\${CLI_TOOL_NAME} [command] [flags]"
EOF
    echo -e "${CLI_COLOR_GREEN}Created root command: ${commands_dir}/root.sh${CLI_COLOR_RESET}"
}

# Add command for bash-cli.sh itself.
# Args: <command_path> [--commands-dir <dir>] [--main-script <script_path>]
_cli_generator_add() {
    local command_path=""
    local commands_dir="commands"
    local main_script_path=""

    local parsed_positional_add=()

    # Parse arguments for add command
    while (( "$#" )); do
        case "$1" in
            --commands-dir)
                if [[ "$2" ]]; then
                    commands_dir="$2"
                    shift 2
                else
                    echo -e "${CLI_COLOR_RED}Error: --commands-dir requires an argument.${CLI_COLOR_RESET}" >&2
                    exit 1
                fi
                ;;
            --main-script)
                if [[ "$2" ]]; then
                    main_script_path="$2"
                    shift 2
                else
                    echo -e "${CLI_COLOR_RED}Error: --main-script requires an argument.${CLI_COLOR_RESET}" >&2
                    exit 1
                fi
                ;;
            -h|--help)
                _cli_generator_display_help
                exit 0
                ;;
            -*) # Unknown flag for add command
                echo -e "${CLI_COLOR_RED}Error: Unknown flag for 'add' command: $1${CLI_COLOR_RESET}" >&2
                exit "$CLI_EX_USAGE"
                ;;
            *) # Positional argument
                parsed_positional_add+=("$1")
                shift
                ;;
        esac
    done

    if [[ "${#parsed_positional_add[@]}" -gt 1 ]]; then
        echo -e "${CLI_COLOR_RED}Error: Too many positional arguments for 'add' command. Expected: <command_path>${CLI_COLOR_RESET}" >&2
        _cli_generator_display_help
        exit 1
    fi
    command_path="${parsed_positional_add[0]}"

    if [[ -z "$command_path" ]]; then
        echo -e "${CLI_COLOR_RED}Error: 'add' command requires <command_path>.${CLI_COLOR_RESET}" >&2
        _cli_generator_display_help
        exit 1
    fi

    # Auto-detect main_script_path if not provided
    if [[ -z "$main_script_path" ]]; then
        local candidate_scripts=()
        local _f _dup
        # 注意：不依赖 .sh 后缀（init mycli 也可以），扫描所有普通文件
        for _f in *.sh *; do
            [[ -f "$_f" ]] || continue
            # 排除框架自身及其副本（内含 cli_run 模板文本）
            [[ "$(basename "$_f")" == "bash-cli.sh" ]] && continue
            grep -q 'CLI_BASH_CLI_VERSION=' "$_f" 2>/dev/null && continue
            # 必须是 shell 脚本（shebang）
            head -1 "$_f" 2>/dev/null | grep -qE '^#!.*(bash|/sh| sh)([[:space:]]|$)' || continue
            # 必须调用 cli_run
            grep -qE 'cli_run[[:space:]]+("[^"]*"|'"'"'[^'"'"']*'"'"'|\$@|\$\*)' "$_f" 2>/dev/null || continue
            # 去重（*.sh 与 * 会重复命中）
            _dup=false
            for _c in "${candidate_scripts[@]:-}"; do [[ "$_c" == "$_f" ]] && { _dup=true; break; }; done
            [[ "$_dup" == "true" ]] || candidate_scripts+=("$_f")
        done

        if [[ "${#candidate_scripts[@]}" -eq 1 ]]; then
            main_script_path="${candidate_scripts[0]}"
            echo -e "${CLI_COLOR_GREEN}Auto-detected main script: ${main_script_path}${CLI_COLOR_RESET}"
        elif [[ "${#candidate_scripts[@]}" -gt 1 ]]; then
            echo -e "${CLI_COLOR_YELLOW}Warning: Multiple potential main scripts found:${CLI_COLOR_RESET}" >&2
            for s in "${candidate_scripts[@]}"; do echo "  - $s" >&2; done
            echo -e "${CLI_COLOR_YELLOW}Please specify the correct main script using --main-script <path>. Skipping main script update.${CLI_COLOR_RESET}" >&2
            main_script_path="" # Prevent update
        else
            echo -e "${CLI_COLOR_YELLOW}Warning: No main CLI script containing 'cli_run \"\$@\"' found in current directory. Skipping main script update.${CLI_COLOR_RESET}" >&2
            main_script_path="" # Prevent update
        fi
    fi

    # 自动补建缺失的父命令（如 add user.add 时自动建 user），否则子命令在帮助里会"隐身"
    local _parent="$command_path"
    while [[ "$_parent" == *.* ]]; do
        _parent="${_parent%.*}"
        local _parent_file="${commands_dir}/${_parent}.sh"
        if [[ ! -f "$_parent_file" ]]; then
            local _pf_func="cli_${_parent//./_}_func"
            mkdir -p "$commands_dir"
            cat << EOF > "$_parent_file"
#!/usr/bin/env bash

# 父命令 '${_parent}'（由 bash-cli.sh add 自动创建；仅展示其子命令帮助）
${_pf_func}() {
    cli_display_help "${_parent}"
}

cli_register_command \\
    "${_parent}" \\
    "${_pf_func}" \\
    "父命令 ${_parent}（含子命令）" \\
    "由 add 自动创建的父命令占位：直接运行会显示其子命令帮助。" \\
    "\${CLI_TOOL_NAME} ${_parent}"
EOF
            chmod +x "$_parent_file"
            echo -e "${CLI_COLOR_YELLOW}Auto-created parent command: ${_parent} (${_parent_file})${CLI_COLOR_RESET}"
            # 把父命令的 source 行插到主脚本（复用 add 的插入逻辑：直接追加在其后由构建顺序保证）
            if [[ -n "$main_script_path" ]] && [[ -f "$main_script_path" ]]; then
                local _pl="source \"\${CLI_HOME}/${_parent_file}\""
                # 只看真正的 source 行（模板里的 "# Example: source ..." 注释不算）
                if ! grep -E '^source ' "$main_script_path" 2>/dev/null | grep -qF "${_parent_file}"; then
                    awk -v line="$_pl" 'BEGIN{done=0} /cli_run "\$@"/ && !done {print line; done=1} {print}' \
                        "$main_script_path" > "${main_script_path}.tmp" && mv "${main_script_path}.tmp" "$main_script_path"
                fi
            fi
        fi
    done

    # For user.add, the file will be commands/user.add.sh, no subdirectories
    local command_file="${commands_dir}/${command_path}.sh"
    mkdir -p "$(dirname "$command_file")" # Ensures 'commands/' exists

    local func_name="cli_${command_path//./_}_func" # Replace dots with underscores for function name
    local example_placeholder="\${CLI_TOOL_NAME} ${command_path}"

    cat << EOF > "$command_file"
#!/usr/bin/env bash

# Function for the '${command_path}' command.
${func_name}() {
    echo "Executing command: ${command_path}"
    echo "Positional arguments: \$@"

    # Example of accessing a global flag
    # local verbose_global=\$(cli_get_global_flag "verbose")
    # if [[ "\$verbose_global" == "true" ]]; then
    #     echo "Verbose output enabled."
    # fi
}

# Register the '${command_path}' command.
cli_register_command \\
    "${command_path}" \\
    "${func_name}" \\
    "A short description for ${command_path}." \\
    "A longer description for the ${command_path} command." \\
    "${example_placeholder}"

# Example of registering a local flag for '${command_path}'
# cli_register_flag \\
#     "${command_path}" \\
#     "example-flag" \\
#     "e" \\
#     "default-value" \\
#     "An example string flag." \\
#     "string" \\
#     "false"
EOF
    echo -e "${CLI_COLOR_GREEN}Generated command file: ${command_file}${CLI_COLOR_RESET}"

    if [[ -n "$main_script_path" ]]; then
        local relative_path_from_main
        # 双端绝对化后计算相对路径（BSD/GNU 通吃，不依赖 realpath --relative-to）
        local _cwd; _cwd="$(pwd -P 2>/dev/null || pwd)"
        local _main_abs _cmd_abs
        _main_abs="$(_bundler_get_abs_path "$main_script_path" "$_cwd")"
        _cmd_abs="$(_bundler_get_abs_path "$command_file" "$_cwd")"
        local _main_dir="${_main_abs%/*}"; [[ "$_main_dir" == "$_main_abs" ]] && _main_dir="."
        relative_path_from_main="$(_cli_relpath "$_main_dir" "$_cmd_abs")"
        local source_line="source \"\${CLI_HOME}/${relative_path_from_main}\""

        # Check if the source line exists, ignoring lines that are comments
        # Using awk to check for the line, and if it's not present or is commented out, insert it.
        # This awk specifically checks for the exact source line, not just a pattern.
        local should_insert=true
        if awk -v s_line_to_check="$source_line" '
            /^[^#]*source "/ && index($0, s_line_to_check) { found_uncommented = 1; exit }
            END { exit !found_uncommented }
        ' "$main_script_path"; then
            should_insert=false
        fi

        if $should_insert; then
            awk -v source_line="$source_line" -v source_marker_regex="^# Example: source.*New style for sub-commands$" '
                { print }
                $0 ~ source_marker_regex && !inserted {
                    print source_line;
                    inserted=1;
                }
            ' "$main_script_path" > "${main_script_path}.tmp" && \
            mv "${main_script_path}.tmp" "$main_script_path" && \
            chmod +x "$main_script_path" # Ensure execute permission is restored

            echo -e "${CLI_COLOR_GREEN}Added source line to ${main_script_path}: ${source_line}${CLI_COLOR_RESET}"
        else
            echo -e "${CLI_COLOR_YELLOW}Source line already exists in ${main_script_path}. Skipping.${CLI_COLOR_RESET}"
        fi
    fi
}


# 升级项目内的框架副本：bash-cli.sh upgrade [main-script]
# - 定位项目目录里的 bash-cli.sh（或按 main-script 所在目录）
# - 备份旧副本 → 写入当前版本 → chmod 755
_cli_generator_upgrade() {
    local target="${1:-}"
    local proj_dir="."
    if [[ -n "$target" ]]; then
        if [[ ! -f "$target" ]]; then
            _bundler_log_error "找不到主脚本: $target"
            return 1
        fi
        proj_dir="${target%/*}"; [[ "$proj_dir" == "$target" ]] && proj_dir="."
    fi
    local dst="${proj_dir%/}/bash-cli.sh"
    local src="${BASH_SOURCE[0]}"
    if [[ ! -f "$dst" ]]; then
        echo -e "${CLI_COLOR_YELLOW}未发现项目内框架副本（${dst}），将直接创建${CLI_COLOR_RESET}"
    else
        local old_ver="unknown"
        old_ver="$(grep -oE 'CLI_BASH_CLI_VERSION="[^"]*"' "$dst" 2>/dev/null | head -1 | cut -d'"' -f2)"
        local bak
        bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
        cp -f "$dst" "$bak" && echo -e "${CLI_COLOR_GREEN}备份旧框架: ${bak}${CLI_COLOR_RESET}"
        echo "  旧版本: ${old_ver:-unknown}"
    fi
    if ! cp -f "$src" "$dst"; then
        _bundler_log_error "写入失败: $dst"
        return 1
    fi
    chmod 755 "$dst"
    echo -e "${CLI_COLOR_GREEN}已升级框架: ${dst} → v${CLI_BASH_CLI_VERSION}${CLI_COLOR_RESET}"
    echo "  提示：如命令行为有变化，可运行 '${dst} add <cmd>' 或查看 CHANGELOG。"
}

# --- Main Logic for bash-cli.sh itself ---

# If bash-cli.sh is executed directly, it acts as the code generator.
if [[ "$(basename "$0")" == "bash-cli.sh" ]]; then
    if [[ "$#" -eq 0 ]]; then
        _cli_generator_display_help
        exit 0
    fi

    command="$1"
    shift

    # Check for help flag for the generator itself
    if [[ "$command" == "-h" || "$command" == "--help" ]]; then
        _cli_generator_display_help
        exit 0
    fi

    # --version / -V / version：打印 bash-cli.sh 自身版本
    if [[ "$command" == "--version" || "$command" == "-V" || "$command" == "version" ]]; then
        printf 'bash-cli.sh %s\n' "$CLI_BASH_CLI_VERSION"
        exit 0
    fi

    case "$command" in
        init)
            _cli_generator_init "$@"
            ;;
        add)
            _cli_generator_add "$@"
            ;;
        upgrade)
            _cli_generator_upgrade "$@"
            ;;
        bundle)
            _cli_generator_bundle "$@"
	    ;;
        *)
            echo -e "${CLI_COLOR_RED}Error: Unknown generator command: '$command'${CLI_COLOR_RESET}" >&2
            echo "Use 'bash-cli.sh init' or 'bash-cli.sh add'."
            echo "For general help: 'bash-cli.sh --help'"
            exit 1
            ;;
    esac
    exit 0
fi

# --- Framework Initialization for Sourced Context ---

# Register the global --help flag
# This must be registered early, before cli_run is called in the main script.
cli_register_global_flag \
    "help" \
    "h" \
    "false" \
    "Show help for command." \
    "bool" \
    "false"

# 全局可观测性 flags（-v/--verbose、-q/--quiet、--trace）
cli_register_global_flag "version" "V" "false" "Print version and exit." "bool" "false"
cli_register_global_flag "verbose" "v" "false" "Verbose output (stderr)." "bool" "false"
cli_register_global_flag "quiet"   "q" "false" "Suppress non-error output." "bool" "false"
cli_register_global_flag "trace"   ""  "false" "Enable shell trace (set -x, stderr)." "bool" "false"

# If this script is sourced, the framework functions are available for the main CLI script.
# No further action needed here, as cli_run will be called by the main script.

