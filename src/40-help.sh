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
