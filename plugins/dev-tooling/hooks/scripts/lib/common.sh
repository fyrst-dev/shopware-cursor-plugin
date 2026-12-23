#!/bin/bash
# Shared functions for MCP tool enforcement hooks
# ================================================
# This library provides common functionality for Cursor beforeShellExecution
# and preToolUse hooks that block bash commands in favor of MCP tools.
#
# Usage:
#   source "${SCRIPT_DIR}/lib/common.sh"
#   parse_hook_input
#   load_mcp_config "php-tooling"  # or "js-tooling"
#   # ... pattern matching ...
#   block_tool "php-tooling" "Description" "phpstan_analyze"

# Global variables set by this library:
#   HOOK_INPUT - The hook-event JSON read from stdin
#   COMMAND - The shell command being checked
#   PROJECT_DIR - Workspace root
#   MCP_CONFIG_JSON - The config read by read_mcp_config (or empty)
#   ENVIRONMENT - Environment from config (native/docker/docker-compose/vagrant/ddev)
#   ENFORCE_MCP_TOOLS - Whether to enforce MCP tools (true/false)

# Resolve the project directory from Cursor hook payloads.
# Prefers CURSOR_PROJECT_DIR, then workspace_roots/cwd from the hook JSON.
# Args: $1 = optional hook JSON string
resolve_project_dir() {
    local input="${1:-}"
    if [[ -n "${PROJECT_DIR:-}" ]]; then
        return 0
    fi
    if [[ -n "${CURSOR_PROJECT_DIR:-}" ]]; then
        PROJECT_DIR="${CURSOR_PROJECT_DIR}"
        return 0
    fi
    if [[ -n "$input" ]]; then
        local root
        root=$(printf '%s' "$input" | jq -r '.workspace_roots[0] // .cwd // empty' 2>/dev/null || true)
        if [[ -n "$root" ]]; then
            PROJECT_DIR="$root"
        fi
    fi
}

# Emit Cursor sessionStart / postToolUse context.
# Args: $1 = unused (kept so callers can pass the event name)
#       $2 = context string
emit_additional_context() {
    local context="$2"
    local json_context
    json_context=$(printf '%s' "${context}" | jq -Rs '.')
    cat <<EOF
{
  "additional_context": ${json_context}
}
EOF
}

# Parse hook input from stdin
# Sets: COMMAND, HOOK_INPUT, PROJECT_DIR (globals)
# Exits 0 if command is empty
parse_hook_input() {
    local input
    input=$(cat)
    HOOK_INPUT="$input"
    resolve_project_dir "$input"
    COMMAND=$(printf '%s' "$input" | jq -r '.command // .tool_input.command // empty')
    if [[ -z "$COMMAND" ]]; then
        exit 0
    fi
}

# Read the MCP config the way the MCP servers find theirs: the file named by
# MCP_PHP_TOOLING_CONFIG or MCP_JS_TOOLING_CONFIG when that variable is set,
# else every file found at the servers' locations, deep-merged with later
# locations winning. A missing override file reads as no config, so the
# defaults apply. So does any file that is empty or does not hold a JSON object:
# merging alone would drop an unreadable file and let a lower-priority file
# decide the result, so every file is checked before the merge.
# Args: $1 = config prefix ("php-tooling" or "js-tooling")
#       $2 = project directory, may be empty
# Sets: MCP_CONFIG_JSON - the merged config object, or empty when none is read
read_mcp_config() {
    local config_prefix="$1" project_dir="$2"
    local override="" location
    local -a files=()
    MCP_CONFIG_JSON=""

    case "$config_prefix" in
        php-tooling) override="${MCP_PHP_TOOLING_CONFIG:-}" ;;
        js-tooling) override="${MCP_JS_TOOLING_CONFIG:-}" ;;
    esac

    if [[ -n "$override" ]]; then
        if [[ -f "$override" ]]; then
            files=("$override")
        fi
    elif [[ -n "$project_dir" ]]; then
        # Merge order of CONFIG_LOCATIONS in templates/mcp-shared/config.sh.
        for location in "" .aiassistant/ .amazonq/ .cline/ .cursor/ .kiro/ .windsurf/ .zed/ .claude/; do
            if [[ -f "${project_dir}/${location}.mcp-${config_prefix}.json" ]]; then
                files+=("${project_dir}/${location}.mcp-${config_prefix}.json")
            fi
        done
    fi

    if [[ ${#files[@]} -eq 0 ]]; then
        return 0
    fi

    local file
    for file in "${files[@]}"; do
        if ! jq -e 'type == "object"' "$file" >/dev/null 2>&1; then
            return 0
        fi
    done

    MCP_CONFIG_JSON=$(jq -s 'reduce .[] as $config ({}; . * $config)' "${files[@]}" 2>/dev/null) || MCP_CONFIG_JSON=""
}

# Load MCP config for the project directory
# Args: $1 = config prefix (e.g., "php-tooling", "js-tooling")
# Sets: MCP_CONFIG_JSON, ENVIRONMENT, ENFORCE_MCP_TOOLS (globals)
# Exits 0 if enforcement is disabled
load_mcp_config() {
    local config_prefix="$1"
    ENVIRONMENT=""
    ENFORCE_MCP_TOOLS="true"

    resolve_project_dir "${HOOK_INPUT:-}"
    read_mcp_config "$config_prefix" "${PROJECT_DIR:-}"

    if [[ -n "$MCP_CONFIG_JSON" ]]; then
        # jq's // treats false as absent, so the opt-out is compared explicitly.
        local settings
        settings=$(jq -r '"\(.enforce_mcp_tools != false)\t\(.environment // "")"' <<< "$MCP_CONFIG_JSON")
        ENFORCE_MCP_TOOLS="${settings%%$'\t'*}"
        ENVIRONMENT="${settings#*$'\t'}"
    fi

    if [[ "$ENFORCE_MCP_TOOLS" == "false" ]]; then
        exit 0
    fi
}

# Block a tool with formatted message.
# Tool names carry no host prefix. The message names the tool and its server.
# Args: $1 = MCP server name (e.g., "php-tooling")
#       $2 = description of what to use instead
#       $3... = tool names, one or more (e.g., "ecs_check" "ecs_fix")
# Outputs Cursor deny JSON on stdout, a human message on stderr, exits 2
block_tool() {
    local server="$1"
    local description="$2"
    shift 2

    local tools="" name
    for name in "$@"; do
        tools+="${tools:+ or }\`${name}\`"
    done

    local message
    message="Use ${tools} on the \`${server}\` MCP server instead!"
    message+=$'\n\n'"Bad command detected: ${COMMAND}"
    message+=$'\n\n'"${description}"

    if [[ -n "$ENVIRONMENT" ]]; then
        message+=$'\n\n'"MCP tools handle the '${ENVIRONMENT}' environment and project configuration automatically."
    else
        message+=$'\n\n'"MCP tools handle environment detection (native/docker/docker-compose/vagrant/ddev) and directory context automatically."
    fi

    printf '%s\n' "$message" >&2
    jq -n --arg msg "$message" '{permission: "deny", user_message: $msg, agent_message: $msg}'
    exit 2
}
