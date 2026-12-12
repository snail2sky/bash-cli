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
