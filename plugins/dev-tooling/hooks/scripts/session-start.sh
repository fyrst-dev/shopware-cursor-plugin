#!/usr/bin/env bash
# sessionStart hook: inject MCP dev tool usage directives + scopes metadata.
set -euo pipefail

# Cursor writes hook-event JSON to stdin; drain it so the harness write
# cannot block on a payload larger than the pipe buffer.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

HOOK_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROMPT_FILE="${HOOK_DIR}/prompts/mcp-tool-directives.md"

# Input that is not JSON names no directory; the directives still go out, so a
# resolve failure leaves PROJECT_DIR empty instead of aborting under set -e.
HOOK_INPUT=$(cat)
resolve_project_dir "$HOOK_INPUT" || true

is_enforced() {
    command -v jq &>/dev/null || return 0
    read_mcp_config "$1" "${PROJECT_DIR:-}"
    [[ -z "${MCP_CONFIG_JSON}" ]] && return 0
    [[ $(jq -r '.enforce_mcp_tools != false' <<< "${MCP_CONFIG_JSON}") == "true" ]]
}

# _render_scopes_section <config-prefix>
# Echoes a markdown block describing the declared scopes, or nothing when
# no scopes are present.
_render_scopes_section() {
    local prefix="$1"
    command -v jq &>/dev/null || return 0
    read_mcp_config "${prefix}" "${PROJECT_DIR:-}"
    [[ -z "${MCP_CONFIG_JSON}" ]] && return 0

    local has_scopes
    has_scopes=$(jq -r '.scopes // {} | keys | length' <<< "${MCP_CONFIG_JSON}" 2>/dev/null || echo "0")
    [[ "${has_scopes}" -eq 0 ]] && return 0

    local default_scope names
    default_scope=$(jq -r '.default_scope // "shopware"' <<< "${MCP_CONFIG_JSON}")
    names=$(jq -r '.scopes | keys | join(", ")' <<< "${MCP_CONFIG_JSON}")

    local ignore_note=""
    if [[ "${prefix}" == "js-tooling" ]]; then
        ignore_note=$'\n\n'"\`lint_all\`, \`lint_twig\`, \`unit_setup\`, \`vite_build\`, \`webpack_build\` and \`vitest_run\` ignore the default scope and run against the core package; \`ludtwig_check\` and \`ludtwig_fix\` take no scope at all and always run there."
    fi

    cat <<EOF

## ${prefix} scopes

Default scope: ${default_scope}
Declared scopes: shopware (implicit), ${names}

Scope determines cwd, configs, and bootstrap prereqs for ${prefix} MCP tools.
Tools accept an optional \`scope\` argument that overrides the default for
one call. Pass \`scope: "shopware"\` to target project-root code while a plugin
scope is the default.${ignore_note}
EOF
}

php_enforced=0
js_enforced=0
is_enforced "php-tooling" && php_enforced=1
is_enforced "js-tooling" && js_enforced=1
enforced=$(( php_enforced || js_enforced ))

# Scopes are reported for every config that declares them, whatever
# enforce_mcp_tools says: the flag controls the directives that steer to the
# tools, not the scope metadata those tools accept.
scopes_block=""
scopes_block+=$(_render_scopes_section "php-tooling")
scopes_block+=$(_render_scopes_section "js-tooling")

[[ "${enforced}" -eq 0 && -z "${scopes_block}" ]] && exit 0

# _render_directives <prompt-file>
# Drops every line naming an opted-out language's server, so the prompt never directs to tools not enforced.
_render_directives() {
    local languages="PHP and JavaScript"
    [[ "${js_enforced}" -eq 0 ]] && languages="PHP"
    [[ "${php_enforced}" -eq 0 ]] && languages="JavaScript"
    awk -v php="${php_enforced}" -v js="${js_enforced}" -v languages="${languages}" '
        NR == 1 { sub(/PHP and JavaScript/, languages) }
        /`php-tooling`/ && php == 0 { next }
        /`js-(admin|storefront)-tooling`/ && js == 0 { next }
        /^$/ { blank = 1; next }
        {
            if (blank && printed) print ""
            blank = 0; printed = 1
            print
        }
    ' "$1"
}

context=""
if [[ "${enforced}" -eq 1 ]]; then
    if [[ -f "$PROMPT_FILE" ]]; then
        context=$(_render_directives "$PROMPT_FILE")
    fi
fi

if [[ -n "${scopes_block}" ]]; then
    context+="${scopes_block}"
fi

emit_additional_context "sessionStart" "${context}"
exit 0
