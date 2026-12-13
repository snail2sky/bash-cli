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
