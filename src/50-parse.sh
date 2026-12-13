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
