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
        echo -e "${CLI_COLOR_YELLOW}Warning: Unexpected positional arguments for root command: \${CLI_POSITIONAL_ARGS[*]}${CLI_COLOR_RESET}" >&2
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

