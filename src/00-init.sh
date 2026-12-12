#!/usr/bin/env bash
# bash-cli.sh — 版本由 build.sh 从仓库根 VERSION 文件注入（勿手改下一行）
CLI_BASH_CLI_VERSION="__BASH_CLI_VERSION__"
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
