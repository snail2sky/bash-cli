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
