#!/usr/bin/env bats
# bats file_tags=dev-tooling,session-start
bats_require_minimum_version 1.11.0

load 'test_helper/common_setup'

SESSION_SCRIPT="${REPO_ROOT}/plugins/dev-tooling/hooks/scripts/session-start.sh"

run_session_start() {
    run bash -c 'echo "{}" | bash "$1"' _ "$SESSION_SCRIPT"
}

# ============================================================================
# JSON output structure
# ============================================================================

# bats test_tags=output
@test "outputs valid JSON with additional_context" {
    run_session_start
    assert_success
    echo "$output" | jq -e . >/dev/null
    echo "$output" | jq -e '.additional_context | type == "string"'
    echo "$output" | jq -e '.additional_context | length > 0'
    echo "$output" | jq -e 'has("hookSpecificOutput") | not'
}

# ============================================================================
# enforce_mcp_tools: false — disables SessionStart output
# ============================================================================

# bats test_tags=config
@test "silent when both php and js enforcement disabled" {
    setup_config "php-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    setup_config "js-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    run_session_start
    assert_success
    assert_output ""
}

@test "outputs when only php enforcement disabled" {
    setup_config "php-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    setup_config "js-tooling" '{"environment": "native", "enforce_mcp_tools": true}'
    run_session_start
    assert_success
    echo "$output" | jq -e '.additional_context | length > 0'
}

@test "outputs when only js enforcement disabled" {
    setup_config "php-tooling" '{"environment": "native", "enforce_mcp_tools": true}'
    setup_config "js-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    run_session_start
    assert_success
    echo "$output" | jq -e '.additional_context | length > 0'
}

# The servers merge every config file they find, later locations winning, so
# a `.claude/` file without the key leaves the root file's opt-out in force.
# bats test_tags=config
@test "silent when the root configs opt out and .claude configs omit the key" {
    setup_config "php-tooling" '{"enforce_mcp_tools": false}'
    setup_config "js-tooling" '{"enforce_mcp_tools": false}'
    mkdir -p "${BATS_TEST_TMPDIR}/.claude"
    echo '{"environment": "native"}' > "${BATS_TEST_TMPDIR}/.claude/.mcp-php-tooling.json"
    echo '{"environment": "native"}' > "${BATS_TEST_TMPDIR}/.claude/.mcp-js-tooling.json"
    run_session_start
    assert_success
    assert_output ""
}

# bats test_tags=config
@test "silent when the MCP_*_CONFIG files opt out over enforcing project configs" {
    echo '{"enforce_mcp_tools": false}' > "${BATS_TEST_TMPDIR}/php-override.json"
    echo '{"enforce_mcp_tools": false}' > "${BATS_TEST_TMPDIR}/js-override.json"
    MCP_PHP_TOOLING_CONFIG="${BATS_TEST_TMPDIR}/php-override.json" \
        MCP_JS_TOOLING_CONFIG="${BATS_TEST_TMPDIR}/js-override.json" \
        run_session_start
    assert_success
    assert_output ""
}

# Each server's directives follow its own enforce_mcp_tools: the opted-out side
# loses its language in the lead line and its tool lines, the other keeps both.
# bats test_tags=config
@test "omits the PHP directives when only php enforcement is disabled" {
    setup_config "php-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    setup_config "js-tooling" '{}'
    run_session_start
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    assert_line --index 0 "ALWAYS use MCP dev tools for JavaScript operations — NEVER run these via Bash."
    refute_output --partial "phpstan_analyze"
    assert_output --partial "On the \`js-admin-tooling\` MCP server: \`eslint_check\`"
    assert_output --partial "On the \`js-storefront-tooling\` MCP server: \`eslint_check\`"
}

# bats test_tags=config
@test "omits the JavaScript directives when only js enforcement is disabled" {
    setup_config "php-tooling" '{}'
    setup_config "js-tooling" '{"environment": "native", "enforce_mcp_tools": false}'
    run_session_start
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    assert_line --index 0 "ALWAYS use MCP dev tools for PHP operations — NEVER run these via Bash."
    assert_output --partial "On the \`php-tooling\` MCP server: \`phpstan_analyze\`"
    refute_output --partial "On the \`js-admin-tooling\` MCP server:"
    refute_output --partial "On the \`js-storefront-tooling\` MCP server:"
}

# Beyond the tool lines, no paragraph may steer to the opted-out language's
# tools: the worktree ludtwig note naming `php-tooling`, the cross-server
# parallel example, the runner's per-language check lists, the Storefront test
# split. The language-neutral guidance stays.
directives_for_opt_out() {
    local opted_out="$1"
    local project="${BATS_TEST_TMPDIR}/opt-out-project"
    mkdir -p "$project"
    echo '{"enforce_mcp_tools": false}' > "${project}/.mcp-${opted_out}.json"
    export CURSOR_PROJECT_DIR="$project"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    refute_output --partial $'\n\n\n'
}

# bats test_tags=config
@test "a php opt-out leaves no PHP-steering text in the directives" {
    directives_for_opt_out "php-tooling"
    refute_output --partial "\`php-tooling\`"
    refute_output --partial "phpunit_run"
    refute_output --partial "PHPStan"
    refute_output --partial "ecs_fix"
    assert_output --partial "delegate it to the \`dev-tooling-runner\` subagent"
    assert_output --partial "NEVER symlink vendor/ from the launch tree"
    assert_output --partial "Call tools on the SAME server sequentially"
    assert_output --partial "\`vitest_run\` on the \`js-storefront-tooling\` MCP server covers the component suite"
}

# bats test_tags=config
@test "a js opt-out leaves no JavaScript-steering text in the directives" {
    directives_for_opt_out "js-tooling"
    refute_output --partial "\`js-admin-tooling\`"
    refute_output --partial "\`js-storefront-tooling\`"
    refute_output --partial "jest_run"
    refute_output --partial "ESLint"
    refute_output --partial "ludtwig"
    assert_output --partial "delegate it to the \`dev-tooling-runner\` subagent"
    assert_output --partial "NEVER symlink vendor/ from the launch tree"
    assert_output --partial "Call tools on the SAME server sequentially"
    assert_output --partial "On the \`php-tooling\` MCP server: \`phpstan_analyze\`"
}

@test "outputs when no config files exist" {
    export CURSOR_PROJECT_DIR="${BATS_TEST_TMPDIR}/empty"
    mkdir -p "$CURSOR_PROJECT_DIR"
    run_session_start
    assert_success
    echo "$output" | jq -e '.additional_context | length > 0'
}

# ============================================================================
# Project directory: CURSOR_PROJECT_DIR, else workspace_roots / cwd
# ============================================================================

# Run the hook with the given JSON on stdin.
run_session_start_with_input() {
    run bash -c 'printf "%s" "$1" | bash "$2"' _ "$1" "$SESSION_SCRIPT"
}

# bats test_tags=output
@test "directives name no mcp__ tool form" {
    run_session_start
    assert_success
    refute_output --partial "mcp__"
}

# bats test_tags=cwd
@test "reads enforcement from the hook input cwd when CURSOR_PROJECT_DIR is unset" {
    unset CURSOR_PROJECT_DIR
    local project="${BATS_TEST_TMPDIR}/cwd-project"
    mkdir -p "$project"
    echo '{"enforce_mcp_tools": false}' > "${project}/.mcp-php-tooling.json"
    echo '{"enforce_mcp_tools": false}' > "${project}/.mcp-js-tooling.json"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    assert_output ""
}

# bats test_tags=cwd
@test "renders scopes from the hook input cwd when CURSOR_PROJECT_DIR is unset" {
    unset CURSOR_PROJECT_DIR
    local project="${BATS_TEST_TMPDIR}/cwd-project"
    mkdir -p "$project"
    echo '{"scopes": {"plugin-z": {"cwd": "custom/plugins/Z"}}}' > "${project}/.mcp-php-tooling.json"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    assert_output --partial "php-tooling scopes"
    assert_output --partial "plugin-z"
}

# bats test_tags=cwd
@test "CURSOR_PROJECT_DIR wins over the hook input cwd when both are set" {
    local project="${BATS_TEST_TMPDIR}/cwd-project"
    mkdir -p "$project"
    echo '{"scopes": {"plugin-x": {"cwd": "custom/plugins/X"}}}' > "${BATS_TEST_TMPDIR}/.mcp-php-tooling.json"
    echo '{"scopes": {"plugin-z": {"cwd": "custom/plugins/Z"}}}' > "${project}/.mcp-php-tooling.json"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    assert_output --partial "plugin-x"
    refute_output --partial "plugin-z"
}

# bats test_tags=cwd
@test "js scopes note that some tools ignore the default scope" {
    unset CURSOR_PROJECT_DIR
    local project="${BATS_TEST_TMPDIR}/cwd-project"
    mkdir -p "$project"
    echo '{"scopes": {"plugin-z": {"cwd": "custom/plugins/Z"}}}' > "${project}/.mcp-js-tooling.json"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    assert_output --partial "ignore the default scope"
    assert_output --partial "ludtwig_check"
}

# With no scopes declared, the context is the prompt file and nothing else.
# bats test_tags=cwd
@test "emits exactly the directives when no scopes are declared" {
    local project="${BATS_TEST_TMPDIR}/cwd-project"
    mkdir -p "$project"
    run_session_start_with_input "$(jq -cn --arg cwd "$project" '{cwd: $cwd}')"
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    assert_output "$(cat "${REPO_ROOT}/plugins/dev-tooling/hooks/prompts/mcp-tool-directives.md")"
}

# A host whose stdin is empty or is not JSON names no directory. Directives
# still go out.
# bats test_tags=cwd
@test "emits the directives when the hook input is empty" {
    unset CURSOR_PROJECT_DIR
    run_session_start_with_input ""
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    assert_output --partial "ALWAYS use MCP dev tools for PHP and JavaScript operations"
}

# bats test_tags=cwd
@test "emits the directives when the hook input is not JSON" {
    unset CURSOR_PROJECT_DIR
    # The parse error jq reports goes to stderr; the hook's stdout is the JSON.
    # shellcheck disable=SC2016  # the script is single-quoted so the inner bash, not this shell, expands $1
    run --separate-stderr bash -c 'printf "%s" "not json" | bash "$1"' _ "$SESSION_SCRIPT"
    assert_success
    run jq -r '.additional_context' <<< "$output"
    assert_success
    assert_output --partial "ALWAYS use MCP dev tools for PHP and JavaScript operations"
}
