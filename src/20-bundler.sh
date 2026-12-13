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
